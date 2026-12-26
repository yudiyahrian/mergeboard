//! One room for each board.

use axum::body::Bytes;
use axum::extract::ws::{Message, WebSocket};
use mergeboard_core::{Board, Heard, Link, Seen, Trouble, left};
use std::collections::HashMap;
use std::io;
use std::path::PathBuf;
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};
use std::time::Duration;
use tokio::sync::broadcast::error::RecvError;
use tokio::sync::{broadcast, watch};
use tokio::time::{interval, sleep};

/// A board is saved this long after a change, together with everything that follows until then.
const SAVE_AFTER: Duration = Duration::from_secs(1);
/// Some networks close a connection when nothing is said for a minute.
const SAY_SOMETHING: Duration = Duration::from_secs(25);

fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

/// What the others in a room have to know. `by` is the number of a connection.
#[derive(Clone, Debug)]
enum Event {
    Changed { by: u64 },
    Person { by: u64, message: Bytes },
}

#[derive(Debug)]
struct Room {
    board: Mutex<Board>,
    file: PathBuf,
    events: broadcast::Sender<Event>,
    changes: watch::Sender<u64>,
    /// The last thing that every connection told about its person. Somebody new gets to know them
    /// all at once.
    people: Mutex<HashMap<u64, Option<Bytes>>>,
    is_saving: tokio::sync::Mutex<()>,
}

impl Room {
    async fn load(file: PathBuf) -> io::Result<Self> {
        // The server never changes anything, so its number does not matter.
        let mut board = Board::new(0);
        match tokio::fs::read(&file).await {
            Ok(bytes) => {
                let broken = |_| io::Error::new(io::ErrorKind::InvalidData, format!("{} is damaged", file.display()));
                board.merge(&bytes).map_err(broken)?;
            }
            Err(error) if error.kind() == io::ErrorKind::NotFound => {}
            Err(error) => return Err(error),
        }
        Ok(Self {
            board: Mutex::new(board),
            file,
            events: broadcast::channel(256).0,
            changes: watch::Sender::new(0),
            people: Mutex::default(),
            is_saving: tokio::sync::Mutex::default(),
        })
    }

    /// Writes a new file first, so there is always a whole one, even if the power goes out.
    async fn save(&self) {
        let _one_at_a_time = self.is_saving.lock().await;
        let bytes = lock(&self.board).changes_since(&Seen::default());
        let new = self.file.with_extension("new");
        let saved = match tokio::fs::write(&new, bytes).await {
            Ok(()) => tokio::fs::rename(&new, &self.file).await,
            Err(error) => Err(error),
        };
        if let Err(error) = saved {
            eprintln!("Could not save {}: {error}", self.file.display());
        }
    }
}

#[derive(Debug)]
pub struct Rooms {
    folder: PathBuf,
    /// Only the rooms in which somebody is.
    open: tokio::sync::Mutex<HashMap<String, Arc<Room>>>,
    count: Mutex<u64>,
}

impl Rooms {
    pub fn new(folder: PathBuf) -> Self {
        Self { folder, open: Default::default(), count: Mutex::default() }
    }

    pub async fn save(&self) {
        let rooms: Vec<_> = self.open.lock().await.values().cloned().collect();
        for room in rooms {
            room.save().await;
        }
    }

    /// Opens the door for connection number `me`.
    async fn enter(&self, name: &str, me: u64) -> io::Result<Arc<Room>> {
        let mut open = self.open.lock().await;
        let room = if let Some(room) = open.get(name) {
            room.clone()
        } else {
            tokio::fs::create_dir_all(&self.folder).await?;
            let room = Arc::new(Room::load(self.folder.join(name).with_extension("board")).await?);
            tokio::spawn(keep_saving(Arc::downgrade(&room), room.changes.subscribe()));
            open.insert(name.to_owned(), room.clone());
            room
        };
        lock(&room.people).insert(me, None);
        Ok(room)
    }

    /// The last one switches off the light.
    async fn leave(&self, name: &str, room: &Room, me: u64) {
        lock(&room.people).remove(&me);
        let is_empty = || lock(&room.people).is_empty();
        if is_empty() {
            room.save().await;
            let mut open = self.open.lock().await;
            // Somebody may have come in while the board was being saved.
            if is_empty() {
                open.remove(name);
            }
        }
    }

    /// Everything that happens between coming in and going out.
    pub async fn visit(&self, name: &str, mut socket: WebSocket) {
        let me = {
            let mut count = lock(&self.count);
            *count += 1;
            *count
        };
        let room = match self.enter(name, me).await {
            Ok(room) => room,
            Err(error) => return eprintln!("Could not open room {name}: {error}"),
        };
        let mut person = None;
        // It does not matter why the connection ended.
        let _ = talk(&room, me, &mut person, &mut socket).await;
        if let Some(person) = person {
            let _ = room.events.send(Event::Person { by: me, message: left(person).into() });
        }
        self.leave(name, &room, me).await;
    }
}

/// Ends when the connection does.
async fn talk(room: &Room, me: u64, person: &mut Option<u64>, socket: &mut WebSocket) -> Result<(), axum::Error> {
    let mut link = Link::default();
    let mut events = room.events.subscribe();
    let mut silence = interval(SAY_SOMETHING);
    let hello = || Message::Binary(Link::hello(&lock(&room.board)).into());

    socket.send(hello()).await?;
    let people: Vec<_> = lock(&room.people).values().flatten().cloned().collect();
    for message in people {
        socket.send(Message::Binary(message)).await?;
    }

    loop {
        let is_news = tokio::select! {
            message = socket.recv() => {
                let Some(message) = message.transpose()? else {
                    return Ok(());
                };
                let Message::Binary(message) = message else {
                    continue;
                };
                let heard = link.hear(&mut lock(&room.board), &message);
                match heard {
                    Ok(Heard::Hello) => true,
                    Ok(Heard::Changes) => {
                        room.changes.send_modify(|count| *count += 1);
                        let _ = room.events.send(Event::Changed { by: me });
                        false
                    }
                    Ok(Heard::Person(number)) => {
                        *person = Some(number);
                        lock(&room.people).insert(me, Some(message.clone()));
                        let _ = room.events.send(Event::Person { by: me, message });
                        false
                    }
                    Ok(Heard::Left(_)) => false,
                    Err(Trouble::Gap) => {
                        socket.send(hello()).await?;
                        false
                    }
                    Err(Trouble::Broken) => return Ok(()),
                }
            }
            event = events.recv() => match event {
                Ok(Event::Changed { by }) => by != me,
                Ok(Event::Person { by, message }) => {
                    if by != me {
                        socket.send(Message::Binary(message)).await?;
                    }
                    false
                }
                // This connection is slow. That is fine, the next message has everything.
                Err(RecvError::Lagged(_)) => true,
                Err(RecvError::Closed) => return Ok(()),
            },
            _ = silence.tick() => {
                socket.send(Message::Ping(Bytes::new())).await?;
                false
            }
        };
        if is_news {
            let news = link.tell(&lock(&room.board));
            if let Some(news) = news {
                socket.send(Message::Binary(news.into())).await?;
            }
        }
    }
}

/// Saves a room from time to time, until it is closed.
async fn keep_saving(room: std::sync::Weak<Room>, mut changes: watch::Receiver<u64>) {
    while changes.changed().await.is_ok() {
        sleep(SAVE_AFTER).await;
        changes.mark_unchanged();
        let Some(room) = room.upgrade() else {
            return;
        };
        room.save().await;
    }
}

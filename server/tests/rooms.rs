//! Real connections to a real server.

use futures_util::{SinkExt, StreamExt};
use mergeboard_core::{Board, Heard, Kind, Link, Point, Seen, Trouble, left};
use mergeboard_server::{Server, Settings};
use std::path::PathBuf;
use std::time::Duration;
use tokio::net::{TcpListener, TcpStream};
use tokio::time::timeout;
use tokio_tungstenite::tungstenite::{Error, Message};
use tokio_tungstenite::{MaybeTlsStream, WebSocketStream, connect_async};

/// A server on a free port, with a folder of its own.
struct Test {
    server: Server,
    address: String,
    folder: PathBuf,
    task: tokio::task::JoinHandle<()>,
}

impl Test {
    async fn start(folder: PathBuf) -> Self {
        let app = folder.join("app");
        std::fs::create_dir_all(&app).unwrap();
        std::fs::write(app.join("index.html"), "the app").unwrap();
        let server = Server::new(Settings { data: folder.join("data"), app });
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let address = listener.local_addr().unwrap().to_string();
        let router = server.router();
        let task = tokio::spawn(async move { axum::serve(listener, router).await.unwrap() });
        Self { server, address, folder, task }
    }

    async fn new(name: &str) -> Self {
        let folder = std::env::temp_dir().join(format!("mergeboard-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&folder);
        Self::start(folder).await
    }

    async fn join(&self, room: &str, board: Board) -> Guest {
        let (socket, _) = connect_async(format!("ws://{}/rooms/{room}", self.address)).await.unwrap();
        let mut guest = Guest { board, link: Link::default(), socket };
        let hello = Link::hello(&guest.board);
        guest.send(hello).await;
        assert_eq!(guest.hear().await, Heard::Hello);
        guest.tell().await;
        guest
    }
}

impl Drop for Test {
    fn drop(&mut self) {
        self.task.abort();
        let _ = std::fs::remove_dir_all(&self.folder);
    }
}

struct Guest {
    board: Board,
    link: Link,
    socket: WebSocketStream<MaybeTlsStream<TcpStream>>,
}

impl Guest {
    async fn send(&mut self, message: Vec<u8>) {
        self.socket.send(Message::Binary(message.into())).await.unwrap();
    }

    async fn tell(&mut self) {
        if let Some(news) = self.link.tell(&self.board) {
            self.send(news).await;
        }
    }

    async fn message(&mut self) -> Option<Result<Message, Error>> {
        timeout(Duration::from_secs(5), self.socket.next()).await.expect("the server says something")
    }

    async fn hear(&mut self) -> Heard {
        loop {
            if let Message::Binary(message) = self.message().await.unwrap().unwrap() {
                return self.link.hear(&mut self.board, &message).unwrap();
            }
        }
    }

    fn note(&self) -> String {
        self.board.items()[0].text.read()
    }
}

fn person(number: u64, more: &[u8]) -> Vec<u8> {
    [&[3], &number.to_le_bytes()[..], more].concat()
}

#[tokio::test]
async fn people_in_a_room_see_the_same() {
    let test = Test::new("same").await;
    let mut ana = test.join("tea", Board::new(1)).await;
    let mut ben = test.join("tea", Board::new(2)).await;
    let mut other = test.join("coffee", Board::new(3)).await;

    ana.board.add(Kind::Note, 1, Point::new(1, 2), Point::new(3, 4));
    ana.board.write(0, 0, 0, "Hello");
    ana.tell().await;
    assert_eq!(ben.hear().await, Heard::Changes);
    assert_eq!(ben.note(), "Hello");

    ben.board.write(0, 5, 0, " Ana");
    ben.tell().await;
    assert_eq!(ana.hear().await, Heard::Changes);
    assert_eq!(ana.note(), "Hello Ana");

    // Another room is another board.
    let nothing = timeout(Duration::from_millis(100), other.hear()).await;
    assert!(nothing.is_err() && other.board.items().is_empty());
}

#[tokio::test]
async fn changes_from_offline_are_merged_later() {
    let test = Test::new("offline").await;
    let mut ana = test.join("a", Board::new(1)).await;
    ana.board.add(Kind::Note, 1, Point::default(), Point::default());
    ana.board.write(0, 0, 0, "Party");
    ana.tell().await;
    let mut ben = test.join("a", Board::new(2)).await;
    assert_eq!(ben.hear().await, Heard::Changes);

    // Ben is on a plane, and both go on.
    ben.socket.close(None).await.unwrap();
    let mut board = ben.board.clone();
    board.write(0, 0, 0, "Friday: ");
    ana.board.write(0, 5, 0, " at 7");
    ana.tell().await;

    let mut ben = test.join("a", board).await;
    assert_eq!(ana.hear().await, Heard::Changes);
    assert_eq!(ben.hear().await, Heard::Changes);
    assert_eq!(ana.note(), "Friday: Party at 7");
    assert_eq!(ben.note(), ana.note());
}

#[tokio::test]
async fn everybody_sees_where_the_others_point() {
    let test = Test::new("people").await;
    let mut ana = test.join("a", Board::new(1)).await;
    ana.send(person(1, b"at the window")).await;
    let mut ben = test.join("a", Board::new(2)).await;
    // Ben came later, but gets to know who is there.
    let Some(Ok(Message::Binary(message))) = ben.message().await else { panic!("no message") };
    assert_eq!(message, person(1, b"at the window"));

    ben.send(person(2, b"at the door")).await;
    assert_eq!(ana.hear().await, Heard::Person(2));
    drop(ben);
    let Some(Ok(Message::Binary(message))) = ana.message().await else { panic!("no message") };
    assert_eq!(message, left(2));
}

#[tokio::test]
async fn a_board_survives_a_restart() {
    let mut test = Test::new("restart").await;
    let mut ana = test.join("a", Board::new(1)).await;
    ana.board.add(Kind::Note, 1, Point::default(), Point::default());
    ana.board.write(0, 0, 0, "Still here");
    ana.tell().await;
    // The server saves when it ends, so it only has to have heard it.
    let mut ben = test.join("a", Board::new(2)).await;
    assert_eq!(ben.hear().await, Heard::Changes);
    test.server.save().await;
    test.task.abort();

    let folder = std::mem::take(&mut test.folder);
    let test = Test::start(folder).await;
    let mut cem = test.join("a", Board::new(3)).await;
    assert_eq!(cem.hear().await, Heard::Changes);
    assert_eq!(cem.note(), "Still here");
}

#[tokio::test]
async fn a_board_is_saved_when_the_last_one_leaves() {
    let test = Test::new("leave").await;
    let mut ana = test.join("a", Board::new(1)).await;
    ana.board.add(Kind::Box, 1, Point::default(), Point::default());
    ana.tell().await;
    ana.socket.close(None).await.unwrap();
    while let Some(Ok(_)) = ana.message().await {}

    let file = test.folder.join("data/a.board");
    for _ in 0..500 {
        if file.exists() {
            break;
        }
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    let mut board = Board::new(9);
    board.merge(&std::fs::read(file).unwrap()).unwrap();
    assert_eq!(board.changes_since(&Seen::default()), ana.board.changes_since(&Seen::default()));
}

#[tokio::test]
async fn nonsense_ends_the_connection_but_not_the_room() {
    let test = Test::new("nonsense").await;
    let mut ana = test.join("a", Board::new(1)).await;
    let mut eve = test.join("a", Board::new(2)).await;
    eve.send(b"\x02nonsense".to_vec()).await;
    assert!(!matches!(eve.message().await, Some(Ok(Message::Binary(_)))));

    ana.board.add(Kind::Box, 1, Point::default(), Point::default());
    ana.tell().await;
    let mut ben = test.join("a", Board::new(3)).await;
    assert_eq!(ben.hear().await, Heard::Changes);
    // A message that got lost: the server says hello again, and then it gets everything.
    ana.board.paint(0, 2);
    ana.link.tell(&ana.board).unwrap();
    ana.board.paint(0, 3);
    ana.tell().await;
    assert_eq!(ana.hear().await, Heard::Hello);
    ana.tell().await;
    assert_eq!(ben.hear().await, Heard::Changes);
    assert_eq!(ben.board.items()[0].color.value, 3);
    assert_eq!(Link::default().hear(&mut ben.board, &[]), Err(Trouble::Broken));
}

/// The first line of the answer, the address it points to, and the body.
async fn get(test: &Test, path: &str) -> (String, String, String) {
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    let mut stream = TcpStream::connect(&test.address).await.unwrap();
    let request = format!("GET {path} HTTP/1.1\r\nHost: {}\r\nConnection: close\r\n\r\n", test.address);
    stream.write_all(request.as_bytes()).await.unwrap();
    let mut answer = String::new();
    stream.read_to_string(&mut answer).await.unwrap();
    let (head, body) = answer.split_once("\r\n\r\n").unwrap();
    let location = head.lines().find_map(|line| line.strip_prefix("location: ")).unwrap_or_default();
    (head.lines().next().unwrap().to_owned(), location.to_owned(), body.to_owned())
}

#[tokio::test]
async fn the_front_door_leads_to_a_new_room() {
    let test = Test::new("door").await;
    let (status, location, _) = get(&test, "/").await;
    assert!(status.contains("307") && location.starts_with("/?room=") && location.len() == 19, "{status} {location}");
    assert_ne!(get(&test, "/").await.1, location);
    let (status, _, body) = get(&test, &location).await;
    assert!(status.contains("200") && body == "the app", "{status} {body}");
    assert!(get(&test, "/../data/a.board").await.0.contains("40"));

    let wrong = connect_async(format!("ws://{}/rooms/..%2Fsecret", test.address)).await;
    assert!(matches!(wrong, Err(Error::Http(answer)) if answer.status() == 404));
}

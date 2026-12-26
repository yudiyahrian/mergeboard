//! Many people, many changes, bad connections. In the end, everybody has to see the same.

use mergeboard_core::{Board, Heard, Item, Kind, Link, Point, Seen, Trouble, left};

/// A tiny random number generator, so every run is the same.
struct Dice(u64);

impl Dice {
    fn roll(&mut self, sides: usize) -> usize {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 7;
        self.0 ^= self.0 << 17;
        (self.0.wrapping_mul(0x2545_F491_4F6C_DD1D) >> 33) as usize % sides
    }

    fn point(&mut self) -> Point {
        Point::new(self.roll(9000) as i32 - 500, self.roll(9000) as i32 - 500)
    }
}

/// What a person sees, from the back to the front.
fn picture(board: &Board) -> Vec<String> {
    let mut items: Vec<&Item> = board.items().iter().collect();
    items.sort_by_key(|item| item.depth());
    let show = |item: &Item| {
        let path: Vec<_> = item.path.iter().map(|(_, point)| (point.x, point.y)).collect();
        let (place, size) = (item.place.value, item.size.value);
        let (color, gone, text) = (item.color.value, item.gone.value, item.text.read());
        format!("{:?} {:?} {place:?} {size:?} {color} gone:{gone} {text:?} {path:?}", item.id, item.kind)
    };
    items.into_iter().map(show).collect()
}

fn text(board: &Board, item: usize) -> String {
    board.items()[item].text.read()
}

/// Both tell each other everything, and their messages cross on the way.
fn meet(a: &mut Board, b: &mut Board) {
    let (mut to_b, mut to_a) = (Link::default(), Link::default());
    let (hello_b, hello_a) = (Link::hello(a), Link::hello(b));
    assert_eq!(to_a.hear(b, &hello_b), Ok(Heard::Hello));
    assert_eq!(to_b.hear(a, &hello_a), Ok(Heard::Hello));
    let (news_b, news_a) = (to_b.tell(a), to_a.tell(b));
    if let Some(message) = news_b {
        assert_eq!(to_a.hear(b, &message), Ok(Heard::Changes));
    }
    if let Some(message) = news_a {
        assert_eq!(to_b.hear(a, &message), Ok(Heard::Changes));
    }
    assert_eq!((to_a.waiting(b), to_b.waiting(a)), (0, 0));
    assert_eq!(picture(a), picture(b));
    assert_eq!(a.seen(), b.seen());
}

/// Does anything that a person can do.
fn play(board: &mut Board, dice: &mut Dice) {
    if dice.roll(3) == 0 {
        board.finish_step();
    }
    let count = board.items().len();
    if count == 0 || dice.roll(8) == 0 {
        let kind = Kind::ALL[dice.roll(5)];
        let (place, size) = (dice.point(), dice.point());
        board.add(kind, dice.roll(6) as u8, place, size);
        return;
    }
    let item = dice.roll(count);
    match dice.roll(12) {
        0 | 1 => board.place(item, dice.point()),
        2 => board.resize(item, dice.point()),
        3 => board.paint(item, dice.roll(6) as u8),
        4 => board.to_front(item),
        5 => board.remove(item),
        6 => _ = board.undo(),
        7 => _ = board.redo(),
        8 => {
            let points: Vec<_> = (0..dice.roll(5)).map(|_| dice.point()).collect();
            board.draw(item, &points);
        }
        _ => {
            let word = ["a", "bc", "def", "", "🙂é"][dice.roll(5)];
            let length = text(board, item).chars().count();
            board.write(item, dice.roll(length + 1), dice.roll(4), word);
        }
    }
}

#[test]
fn everybody_ends_up_with_the_same_board() {
    for seed in 1..=400 {
        let mut dice = Dice(seed * 0x9E37_79B9);
        let count = 2 + dice.roll(4);
        let mut boards: Vec<_> = (0..count).map(|n| Board::new(seed * 100 + n as u64)).collect();
        for _ in 0..150 {
            let one = dice.roll(count);
            if dice.roll(10) > 0 {
                play(&mut boards[one], &mut dice);
            } else {
                let two = (one + 1 + dice.roll(count - 1)) % count;
                let [a, b] = boards.get_disjoint_mut([one, two]).expect("two people");
                meet(a, b);
            }
        }
        // Everybody tells the first one, and then the first one tells everybody.
        let (first, rest) = boards.split_first_mut().expect("somebody");
        for _ in 0..2 {
            rest.iter_mut().for_each(|board| meet(first, board));
        }
        for board in rest {
            assert_eq!(picture(first), picture(board), "seed {seed}");
        }
        // Somebody new gets the whole board at once.
        let mut new = Board::new(1);
        new.merge(&first.changes_since(&Seen::default())).expect("the whole board");
        assert_eq!(picture(first), picture(&new));
    }
}

#[test]
fn changes_can_arrive_in_any_order_and_more_than_once() {
    for seed in 1..=100 {
        let mut start = Board::new(9);
        let note = start.add(Kind::Note, 1, Point::new(10, 10), Point::new(80, 80));
        start.write(note, 0, 0, "Buy milk");
        let base = start.changes_since(&Seen::default());

        let changes: Vec<_> = (1..=3)
            .map(|person| {
                let mut board = Board::new(person);
                board.merge(&base).expect("the start");
                let mut dice = Dice(seed * 1000 + person);
                let pen = board.add(Kind::Pen, 1, dice.point(), Point::default());
                for _ in 0..20 {
                    play(&mut board, &mut dice);
                    board.draw(pen, &[dice.point()]);
                }
                board.changes_since(start.seen())
            })
            .collect();

        let mut pictures = Vec::new();
        for order in [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]] {
            let mut board = Board::new(50);
            board.merge(&base).expect("the start");
            for _ in 0..2 {
                order.iter().for_each(|&person| board.merge(&changes[person]).expect("changes"));
                pictures.push(picture(&board));
            }
        }
        assert!(pictures.iter().all(|picture| *picture == pictures[0]), "seed {seed}");
    }
}

/// Two people with the same note, who do not see each other.
fn two_with_a_note(words: &str) -> (Board, Board) {
    let (mut ana, mut ben) = (Board::new(1), Board::new(2));
    let note = ana.add(Kind::Note, 1, Point::new(0, 0), Point::new(800, 800));
    ana.write(note, 0, 0, words);
    ana.finish_step();
    meet(&mut ana, &mut ben);
    (ana, ben)
}

#[test]
fn different_changes_to_the_same_note_all_happen() {
    let (mut ana, mut ben) = two_with_a_note("Party");
    ana.place(0, Point::new(400, 100));
    ana.write(0, 5, 0, " at 7");
    ben.paint(0, 4);
    ben.resize(0, Point::new(900, 700));
    ben.write(0, 0, 0, "Friday: ");
    meet(&mut ana, &mut ben);
    let note = &ana.items()[0];
    assert_eq!((note.place.value, note.color.value, note.size.value), (Point::new(400, 100), 4, Point::new(900, 700)));
    assert_eq!(text(&ana, 0), "Friday: Party at 7");
}

#[test]
fn words_are_not_mixed() {
    // Written from the first letter to the last one, or always at the start of the word.
    for (is_forward, is_other_forward) in [(true, true), (true, false), (false, true), (false, false)] {
        let (mut ana, mut ben) = two_with_a_note("Hello!");
        for (board, word, forward) in [(&mut ana, " dear", is_forward), (&mut ben, " world", is_other_forward)] {
            for (n, glyph) in word.chars().enumerate() {
                let (at, glyph) = if forward { (5 + n, glyph) } else { (5, word.chars().rev().nth(n).unwrap()) };
                board.write(0, at, 0, &glyph.to_string());
            }
        }
        meet(&mut ana, &mut ben);
        let text = text(&ana, 0);
        assert!(["Hello dear world!", "Hello world dear!"].contains(&text.as_str()), "{text}");
    }
}

#[test]
fn a_letter_that_was_removed_by_one_stays_away() {
    let (mut ana, mut ben) = two_with_a_note("Buy some milk");
    ana.write(0, 4, 5, "");
    ben.write(0, 9, 4, "bread");
    meet(&mut ana, &mut ben);
    assert_eq!(text(&ben, 0), "Buy bread");
}

#[test]
fn undo_leaves_the_others_alone() {
    let (mut ana, mut ben) = two_with_a_note("One");
    ana.write(0, 3, 0, " two");
    ana.finish_step();
    ana.paint(0, 3);
    ana.finish_step();
    ana.place(0, Point::new(1, 1));
    meet(&mut ana, &mut ben);
    ben.write(0, 7, 0, " three");
    ben.place(0, Point::new(2, 2));
    meet(&mut ana, &mut ben);

    // The place belongs to Ben now, so the first thing to undo is the color.
    assert!(ana.undo());
    assert_eq!((ana.items()[0].place.value, ana.items()[0].color.value), (Point::new(2, 2), 1));
    assert!(ana.undo());
    assert_eq!(text(&ana, 0), "One three");
    assert!(ana.redo() && ana.redo());
    assert_eq!((text(&ana, 0), ana.items()[0].color.value), ("One two three".into(), 3));
    meet(&mut ana, &mut ben);

    // Ben removes the note, which Ana cannot undo. But Ben can.
    ben.finish_step();
    ben.remove(0);
    meet(&mut ana, &mut ben);
    assert!(ana.items()[0].gone.value);
    assert!(ben.undo());
    meet(&mut ana, &mut ben);
    assert!(!ana.items()[0].gone.value);
}

#[test]
fn undo_goes_all_the_way_back_and_forth() {
    for seed in 1..=300 {
        let mut dice = Dice(seed * 7919);
        let mut board = Board::new(seed);
        let mut pictures = vec![picture(&board)];
        for _ in 0..40 {
            for _ in 0..=dice.roll(4) {
                match dice.roll(3) {
                    0 if !board.items().is_empty() => {
                        let item = dice.roll(board.items().len());
                        let length = text(&board, item).chars().count();
                        board.write(item, dice.roll(length + 1), dice.roll(3), "xyz");
                    }
                    1 if !board.items().is_empty() => {
                        let item = dice.roll(board.items().len());
                        board.place(item, dice.point());
                        board.paint(item, dice.roll(6) as u8);
                    }
                    _ => {
                        let place = dice.point();
                        board.add(Kind::Note, 0, place, place);
                    }
                }
            }
            board.finish_step();
            pictures.push(picture(&board));
        }
        // Things that are not there yet are gone, so only the others are compared.
        let visible = |board: &Board| -> Vec<String> {
            picture(board).into_iter().filter(|line| line.contains("gone:false")).collect()
        };
        let steps = pictures.len() - 1;
        for step in (0..steps).rev() {
            assert!(board.undo());
            assert_eq!(visible(&board), pictures[step], "seed {seed}, back to step {step}");
        }
        assert!(!board.undo());
        for (step, goal) in pictures.iter().enumerate().skip(1) {
            assert!(board.redo());
            assert_eq!(visible(&board), *goal, "seed {seed}, forth to step {step}");
        }
        assert!(!board.redo());
    }
}

#[test]
fn a_lost_message_is_noticed() {
    let (mut ana, mut ben) = two_with_a_note("Hi");
    let (mut to_ben, mut to_ana) = (Link::default(), Link::default());
    to_ben.hear(&mut ana, &Link::hello(&ben)).unwrap();
    to_ana.hear(&mut ben, &Link::hello(&ana)).unwrap();
    assert_eq!(to_ben.tell(&ana), None);

    ana.place(0, Point::new(5, 5));
    let lost = to_ben.tell(&ana);
    assert!(lost.is_some());
    ana.paint(0, 2);
    let before = picture(&ben);
    assert_eq!(to_ana.hear(&mut ben, &to_ben.tell(&ana).unwrap()), Err(Trouble::Gap));
    assert_eq!(picture(&ben), before);

    to_ben.hear(&mut ana, &Link::hello(&ben)).unwrap();
    assert_eq!(to_ana.hear(&mut ben, &to_ben.tell(&ana).unwrap()), Ok(Heard::Changes));
    assert_eq!(picture(&ben), picture(&ana));
    assert_eq!(to_ana.hear(&mut ben, &left(1)), Ok(Heard::Left(1)));
}

#[test]
fn a_damaged_message_does_no_harm() {
    let mut dice = Dice(4242);
    let mut board = Board::new(3);
    (0..400).for_each(|_| play(&mut board, &mut dice));
    let whole = [vec![2], board.changes_since(&Seen::default())].concat();
    let mut good = 0;
    for run in 0..60_000 {
        let mut message = whole.clone();
        match run % 3 {
            0 => message.truncate(dice.roll(whole.len())),
            1 => (0..=dice.roll(3)).for_each(|_| message[dice.roll(whole.len())] = dice.roll(256) as u8),
            _ => message = (0..dice.roll(60)).map(|_| dice.roll(256) as u8).collect(),
        }
        let mut other = Board::new(4);
        if Link::default().hear(&mut other, &message).is_ok() {
            // Another color is still a color. But it has to be a board that works.
            good += 1;
            (0..5).for_each(|_| play(&mut other, &mut dice));
            other.changes_since(&Seen::default());
        } else {
            assert!(other.items().is_empty() && *other.seen() == Seen::default());
        }
    }
    assert!((100..30_000).contains(&good), "{good}");
}

#[test]
fn messages_are_short() {
    let (mut ana, ben) = two_with_a_note("");
    let known = ben.seen().clone();
    // Only the last one of many places matters.
    (0..1000).for_each(|n| ana.place(0, Point::new(n, n)));
    assert!(ana.changes_since(&known).len() < 30);
    // A letter is a byte, although it can be found among all others.
    let known = ana.seen().clone();
    let story = "Once upon a time there was a board. ".repeat(100);
    for (n, glyph) in story.chars().enumerate() {
        ana.write(0, n, 0, &glyph.to_string());
    }
    assert!(ana.changes_since(&known).len() < story.len() + 30);
    // Removing it all again is a single mark.
    let known = ana.seen().clone();
    ana.write(0, 0, story.len(), "");
    assert!(ana.changes_since(&known).len() < 40);
}

#[test]
fn long_texts_are_no_problem() {
    let mut ana = Board::new(1);
    let note = ana.add(Kind::Note, 0, Point::default(), Point::default());
    let long = "0123456789".repeat(20_000);
    ana.write(note, 0, 0, &long);
    ana.write(note, 100_000, 5, "-");
    let mut ben = Board::new(2);
    ben.merge(&ana.changes_since(&Seen::default())).unwrap();
    assert_eq!(text(&ben, 0), text(&ana, 0));
    assert!(ana.undo());
    assert!(ana.items()[note].gone.value);
}

#[test]
fn a_cursor_stays_at_its_letter() {
    let (mut ana, mut ben) = two_with_a_note("Hello world");
    let anchor = ana.items()[0].text.anchor(5);
    ben.write(0, 0, 0, "Oh. ");
    ben.write(0, 9, 0, "?");
    meet(&mut ana, &mut ben);
    assert_eq!(text(&ana, 0), "Oh. Hello? world");
    assert_eq!(ana.items()[0].text.cursor(anchor), 9);
    // If its letter goes away, it stands where the letter was.
    ben.write(0, 6, 3, "");
    meet(&mut ana, &mut ben);
    assert_eq!((text(&ana, 0).as_str(), ana.items()[0].text.cursor(anchor)), ("Oh. He? world", 6));
    assert_eq!(ana.items()[0].text.cursor(ana.items()[0].text.anchor(0)), 0);
}

#[test]
fn the_last_one_to_the_front_is_in_front() {
    let mut ana = Board::new(1);
    let items: Vec<_> = (0..3).map(|n| ana.add(Kind::Box, n, Point::default(), Point::default())).collect();
    let front = |board: &Board| board.items().iter().max_by_key(|item| item.depth()).unwrap().color.value;
    assert_eq!(front(&ana), 2);
    ana.to_front(items[0]);
    assert_eq!(front(&ana), 0);
    let seen = ana.seen().clone();
    ana.to_front(items[0]);
    assert_eq!(*ana.seen(), seen, "it is already there");
    // At the same time, one of them is in front, but the same one for both.
    let mut ben = Board::new(2);
    meet(&mut ana, &mut ben);
    ana.to_front(items[1]);
    ben.to_front(items[2]);
    meet(&mut ana, &mut ben);
    assert_eq!(front(&ana), front(&ben));
    let behind = items[usize::from(3 - front(&ana))];
    ana.to_front(behind);
    assert_eq!(usize::from(front(&ana)), behind);
}

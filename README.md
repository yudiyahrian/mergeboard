# Mergeboard

A whiteboard on which several people can work at the same time, even while they are offline.

**[Try it in your browser](https://www.yudiya.my.id/demos/mergeboard)**. The demo puts two people side by side, and the zipper between them is the network. Open it, change something on both sides, and close it again. Or press "Show me".

![Two boards with a zipper between them that is just being closed. The same note has been moved on one board and colored on the other](docs/screenshot.png)

- **Automatic merging.** One person moves a note while the other one colors it, and both changes stay. If both write in it, both texts stay.
- **Offline is nothing special.** Every change happens on your own board first and reaches the others as soon as there is a network. A room keeps your board in the browser until then.
- **Live pointers** show where the others are and what they are holding.
- **Undo** only takes back what you did yourself, also when others have kept working.

Keys: `V` select, `P` pen, `N` note, `B` box, `C` circle, `A` arrow, `E` eraser, `Space` zipper. The arrow keys move the selected thing, `Enter` writes in it, and `Delete` removes it.

## How it works

Everybody has the whole board. The changes are exchanged later, in any order, and everybody ends up with the same board without anyone who decides. Data for which this works is called a CRDT.

- **The newest change wins, but for every property on its own.** Position, size, color, order and "is it gone" each remember who changed them and when. This time does not come from a clock, because two clocks never agree. It is a number that is always higher than every number its author has seen (a Lamport clock).
- **Text is a tree of letters.** "The fifth letter" means something else for everybody, but "right after this letter" does not. What one person writes in one go is a branch of its own, so when two people write at the same place, their words end up next to each other and not letter by letter in between. The method is called [Fugue](https://arxiv.org/abs/2305.00583).
- **Only what is missing is sent.** Both sides tell the newest change they know from each person (a version vector) and get the rest. "Show me" merges 16 changes with 665 bytes.
- **The server is not special.** It has a board of its own for every room and talks to everybody the same way as two people talk to each other. So it knows what somebody missed, and it can be restarted at any time.

The core is written in Rust, uses no library and is 139 kB as WebAssembly. The app, the server and the tests all use the same one. In one test, up to five people do random things and meet at random times on 400 boards, and in the end everybody has to see the same. Another one sends 60,000 damaged messages, and none of them may harm a board.

| Folder | What is in it |
| ------ | ------------- |
| `core/` | The board, and how two of them are merged |
| `server/` | Rooms, with axum and WebSockets |
| `app/` | The app, with Flutter |

## Run it

You need [Rust](https://rustup.rs) and [Flutter](https://docs.flutter.dev/get-started) 3.50 or newer.

```sh
rustup target add wasm32-unknown-unknown
./build.sh                       # the app, for the browser
cargo run --release              # the server
```

Then open http://localhost:8787. You get a new room, and its address is the invitation: open it in a second window to be two people. There are no accounts, so everybody who knows the address can draw.

The server reads `PORT` (8787), `DATA` (the folder for the boards) and `APP` (the folder of the app). The demo is at http://localhost:8787/index.html and needs no server at all, a folder on any website is enough.

Tests: `cargo test --workspace`, and `flutter test` in `app/`.

## Built with

[Flutter](https://flutter.dev) for the app, [axum](https://github.com/tokio-rs/axum) for the server. The typefaces are [Familjen Grotesk](https://github.com/Familjen-Sthlm/Familjen-Grotesk) and [Shantell Sans](https://github.com/arrowtype/shantell-sans), under the [Open Font License](app/assets/fonts/OFL.txt).

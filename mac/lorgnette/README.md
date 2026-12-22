# lorgnette

*Held up to small print.* Text off scans and photos: Apple's text recognizer
(the Vision framework), behind an HTTP endpoint, on a Mac in the house. hob
sends it the mail attachments that have no text of their own (MAIL.md,
"Attachments"). It keeps nothing and logs no words.

## API

```
POST /v1/ocr?pages=2-5      Authorization: Bearer <key>; the body is the document itself, at most 25 MB
  -> 200 { "kind": "pdf" | "image", "pages": 45, "pages_read": "2-5", "text": "..." }
GET  /health                no key; 200 { "ok": true } once its models are loaded, 503 until then
```

It takes PDFs, and any image macOS opens (JPEG, PNG, HEIC, TIFF, WebP, GIF),
going by the bytes and ignoring the content type. A PDF is read off its
pixels even where it has a text layer. At most 20 pages are read at a time:
compare `pages_read` with `pages` and ask for the rest. No words on the page
is `"text": ""`.

A refusal is `{ "error": { "code", "message" } }`:

| status | code | |
|---|---|---|
| 400, 411, 431 | `bad_request` | a malformed range, no `Content-Length` |
| 401 | `unauthorized` | |
| 413, 422 | `too_large` | over 25 MB, or over 120 megapixels |
| 415 | `unsupported` | not a PDF or an image |
| 422 | `locked`, `unreadable`, `no_such_page` | the document's own trouble |
| 503 | `starting`, `busy` | try again shortly |

Documents are read one at a time, with four waiting. One that takes over 50
seconds takes the process down with it, and launchd starts another.

## Running

On the Mac, with Xcode and its command-line tools, logged in:

```sh
bin/lorgnette install     # build, make a key (shown once), start now and at every login
bin/lorgnette key         # replace the key
bin/lorgnette status
bin/lorgnette uninstall
```

It listens on 127.0.0.1 and the Mac's tailnet address, port 8381. Then give
hob `HOB_OCR_URL` (`http://<tailnet address>:8381`) and `HOB_OCR_KEY`.

The first start compiles Vision's models, about 25 seconds; they are cached
in `~/Library/Caches/lorgnette`, and later starts take a moment.

## The sandbox

Anyone who can send mail can put a file in front of this, and PDF and image
parsers have a history. So the process runs under `lorgnette.sb`: it cannot
read or write the home directory (its model cache aside), connect out, or
start a program. That narrows what a hostile file could reach. It is not a
wall: the process still runs as the person logged in, and the rest of the
Mac is as readable to it as to any program of theirs.

## Tests

`test/run`, on a Mac: builds it, starts it sandboxed on a spare port, reads
documents it draws for the purpose, and tries the sandbox. Installs nothing.

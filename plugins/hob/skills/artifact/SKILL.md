---
name: artifact
description: Put something on hob as an artifact, right now, and hand back its link. Use for "/hob:artifact <what>", "put that on hob", "upload this to hob", or "make that an artifact".
argument-hint: <a file, or what to publish>
---

Publish this to hob as an artifact, with the hob server's `artifacts_*`
tools: $ARGUMENTS

- No questions. If what to publish is empty or unclear, take it from the
  conversation: the thing you just made or the person just pointed at (a
  write-up, a plan, a page, a chart, a file).
- **A file on disk goes by `artifacts_upload`**, so its bytes do not pass
  through you: ask with the `title` and the `filename`, then send the file to
  the address it answers with, once, with no key:

  ```sh
  curl -sS -X POST -H "Content-Type: application/octet-stream" \
    --data-binary @chart.png "<upload.url>"
  ```

  If hob turns the file down (the bytes are not what the filename says), fix
  it and send again to the same address.
- **Text you have in hand goes by `artifacts_publish`**: something you wrote
  in this conversation and have not saved. With no `media_type` it is
  Markdown.
- Several files are several artifacts, one each. A directory is not an
  artifact: say so, and publish what in it was meant.
- A web page is one self-contained file. It is shown in a sandbox that loads
  nothing from the network, so a page that pulls a library from a CDN will be
  blank: say so if the file does.
- Title: what it is, enough to find it weeks from now. Description: one line
  on what it is and where it came from (repository and branch, if it came out
  of this session's work).
- If this is the next draft of something already published in this
  conversation, or the person names an artifact, set `artifact` and say what
  changed in `note`. Otherwise it is a new artifact.
- Answer with one line: the title and the `url`. If a tool or the upload
  fails, say what it said; do not retry.

# Unhandled AbortError when a frame visit with `data-turbo-action` is replaced quickly

## Problem

Turbo 8.0.23. A link in a `<turbo-frame>` with `data-turbo-action="advance"` (or `replace`) loads
the frame, renders it, and then `fetchResponseLoaded` reads the response body a second time
(`fetchResponse.responseHTML`, a `response.clone().text()`) to record the history entry.

If another visit of the same frame starts after the render but before that second read finishes,
`FrameController#visit` cancels the previous `FetchRequest` (`this.#currentFetchRequest?.cancel()`).
The pending body read then rejects with `AbortError: The user aborted a request.` Nothing catches
it: `FetchRequest#receive` calls the delegate's async `requestSucceededWithResponse` without
awaiting it. The browser logs an unhandled promise rejection.

The same applies when the frame is disconnected in that window (a Drive visit replaces the page),
since `disconnect` also cancels the request.

Visible effect: an error in the console (and in any error tracking). The second visit works.

A second effect of the same delay: after the second read, `fetchResponseLoaded` records the history
entry with `session.visit(frame.src, { willRender: false, … })`, and `Navigator#startVisit` first
calls `stop()`, which stops a Drive form submission in flight. A form outside the frame (or with
`data-turbo-frame="_top"`) submitted between the frame's render and that visit is cancelled
without a trace: the request is aborted and the page does not change.

## Repro

```html
<turbo-frame id="reader">
  <a href="/entries/2" data-turbo-action="advance">Next</a>
</turbo-frame>
```

```js
const frame = document.getElementById("reader")
frame.addEventListener("turbo:frame-render", () => frame.querySelector("a").click(), { once: true })
// Click "Next": the first visit renders, the second starts during turbo:frame-render, and the
// first visit's history read fails with an unhandled AbortError.
```

A user holding a key that clicks "Next" (a keyboard shortcut) hits the same window.

For the second effect: in the frame above, put a `<form method="post" action="/x"
data-turbo-frame="_top">` and submit it from `turbo:frame-render`; its request is aborted.

## Expected

A visit cancelled on purpose ends quietly: `fetchResponseLoaded` (or `receive`) catches an
`AbortError`, as `FetchRequest#perform` already does for the fetch itself. Recording a frame visit
in the history does not stop a form submission that started after the frame rendered (the
history entry needs no new `Visit`, or the response is read once and kept).

## Workaround in Hedgerow

`src/assets/js/controllers/list_state_controller.js#ignoreAbort` calls `preventDefault()` on an
`unhandledrejection` whose reason is an `AbortError` (`unhandledrejection@window` on the shell),
only within a second after a request of the reader frame was cancelled; any other is reported.
`e2e/reading.spec.ts` ("going on in the reader before Turbo has finished the last visit logs no
error") clicks inside `turbo:frame-render` and fails without the workaround.

The second effect has no workaround: the window is the few milliseconds of a second body read, too
short for a person to hit by hand. Tests that send a page-level form right after a reader visit
wait for that visit's `turbo:load` first (`recorded` in `e2e/reading.spec.ts`).

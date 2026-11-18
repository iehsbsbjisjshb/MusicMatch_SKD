# Handoff Report: Non-blocking yt-dlp Strategy

## Observation
- `backend_go/handlers/music.go` contains blocking `yt-dlp` calls in:
    - `searchYouTubeFallback` (`cmd.Start()` / `cmd.Wait()`)
    - `extractAudioURL` (`cmd.Run()`)
- `extractAudioURL` currently uses a `Singleflight`-like pattern (`inflight` map) to deduplicate concurrent requests for the same `videoID`, but the first request still blocks the HTTP handler.
- The project already utilizes WebSockets for backend-frontend communication.

## Logic Chain
1. Synchronous `yt-dlp` calls block HTTP handler goroutines, limiting concurrent request handling capacity.
2. Truly making these calls "non-blocking" to the HTTP handler means the handler cannot return the result immediately.
3. The client needs to receive the `yt-dlp` result asynchronously.
4. Leveraging the existing WebSocket infrastructure allows the backend to push the results to the frontend once the `yt-dlp` command completes in the background.

## Caveats
- This change requires significant updates to both the backend `music` handler and the frontend `chat_provider` (or equivalent) to handle the asynchronous result flow (e.g., handling a `202 Accepted` response and listening for a `stream_url_ready` WebSocket event).

## Conclusion
The proposed strategy is to refactor the `yt-dlp` invocation flow to be truly asynchronous:
1. Update `MusicStreamURLHandler` to check the cache; if MISS, trigger an asynchronous background task (`goroutine` or task queue) for `yt-dlp` and immediately return `202 Accepted` to the client.
2. Implement a result propagation mechanism (via WebSocket) to notify the client when the `yt-dlp` task completes.
3. Maintain the current `Singleflight` deduplication (`inflight` map) within the background task to ensure only one `yt-dlp` process runs per `videoID`.

## Verification Method
- **Static**: Verify `MusicStreamURLHandler` returns `202` for non-cached `videoID`.
- **Dynamic**: Run the modified backend and monitor server logs for background `yt-dlp` execution and WebSocket event emission.
- **Test**: Use `backend_go/handlers/chat_security_test.go` style tests to simulate and verify the asynchronous flow.

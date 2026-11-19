# Analysis Report: Non-blocking yt-dlp Calls

## Observations
- `backend_go/handlers/music.go` contains blocking synchronous `yt-dlp` executions.
- `extractAudioURL` (line 535) uses `cmd.Run()`, which blocks until the process finishes.
- `searchYouTubeFallback` (line 412) uses `cmd.Wait()`, which blocks until the process finishes.
- The system uses `Singleflight` (lines 59-61, 501-510) to mitigate concurrent duplicate requests, but this doesn't prevent blocking the request goroutine.

## Logic Chain
1. `cmd.Run()` and `cmd.Wait()` are synchronous calls in Go's `os/exec` package.
2. When called inside HTTP handlers (`MusicSearchHandler`, `MusicStreamURLHandler`), these block the handler goroutine until `yt-dlp` completes.
3. This reduces server throughput and increases response latency, especially when `yt-dlp` is slow.
4. To make it non-blocking, the handler should delegate the `yt-dlp` execution to an asynchronous worker system.

## Proposed Strategy
1. **Worker Pool Implementation**:
   - Create a buffered channel for incoming `yt-dlp` jobs.
   - Spawn a pool of worker goroutines that read from this channel and execute the `yt-dlp` command.
2. **Channel-based Communication**:
   - Define a job structure:
     ```go
     type ytDlpJob struct {
         args []string
         resultChan chan<- ytDlpResult
     }
     type ytDlpResult struct {
         output []byte
         err    error
     }
     ```
   - Handlers create a `resultChan`, construct a `ytDlpJob`, and send it to the worker channel.
   - Handlers then wait for the result on `resultChan` using a `select` statement with a `context.Context` timeout, allowing them to return early if the timeout is reached.
3. **Singleflight Integration**:
   - Continue using `Singleflight` to ensure duplicate requests for the same `videoID` are handled once, even with the new worker pool. The `Singleflight` group could potentially orchestrate the submission of the job to the worker pool.

## Caveats
- Moving to a worker pool will increase complexity in handling errors and timeouts.
- Need to ensure `yt-dlp` process concurrency limits are still respected (currently not explicitly capped, just naturally limited by CPU/network).

## Conclusion
The blocking synchronous calls are the main bottleneck. Implementing a worker pool for `yt-dlp` execution and leveraging channels with context-based timeouts will allow the handlers to remain responsive even if `yt-dlp` is slow or hanging.

## Verification Method
- Code-level verification: Ensure that handlers no longer call `cmd.Run()` or `cmd.Wait()` directly.
- Stress test: Perform multiple concurrent requests to `/music/search` and `/music/stream-url` while monitoring server response times and goroutine count to ensure the worker pool is behaving as expected.

# Handoff: Blocking yt-dlp calls analysis

## Observation
- `backend_go/handlers/music.go:535`: `cmd.Run()` is called in `extractAudioURL`.
- `backend_go/handlers/music.go:412`: `cmd.Wait()` is called in `searchYouTubeFallback`.
- Both are blocking the calling goroutine until `yt-dlp` exits.

## Logic Chain
- The synchronous execution of `yt-dlp` blocks HTTP handler goroutines.
- Moving execution to a background worker pool using Go channels will decouple HTTP handler execution from external process execution.
- Using `select` with context timeouts ensures handlers remain responsive.

## Caveats
- Implementation complexity is increased.
- Need careful management of the worker pool size.

## Conclusion
The proposed strategy to implement a worker pool is viable and necessary to improve the backend responsiveness. The fix should involve a dedicated worker pool, job/result channels, and context-aware waiting.

## Verification Method
- Code review of the implemented worker pool.
- Performance testing under load (many concurrent requests).

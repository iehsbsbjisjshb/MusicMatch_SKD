package main

import (
	"fmt"
	"net/http"
	"sync"
	"testing"
	"time"
)

func TestMusicEndpointsStress(t *testing.T) {
	if testing.Short() {
		t.Skip("skipping live server stress test in -short mode")
	}
	client := &http.Client{Timeout: 500 * time.Millisecond}
	if resp, err := client.Get("http://localhost:8000/health"); err != nil {
		t.Skip("skipping live server stress test: localhost:8000 is not running")
	} else {
		resp.Body.Close()
	}
	const concurrentRequests = 50
	const urlSearch = "http://localhost:8000/music/search?q=test"
	const urlStream = "http://localhost:8000/music/stream-url?v=test_id"

	var wg sync.WaitGroup
	wg.Add(concurrentRequests * 2)

	start := time.Now()
	for i := 0; i < concurrentRequests; i++ {
		go func() {
			defer wg.Done()
			resp, err := http.Get(urlSearch)
			if err != nil {
				t.Errorf("Search request failed: %v", err)
				return
			}
			resp.Body.Close()
		}()
		go func() {
			defer wg.Done()
			resp, err := http.Get(urlStream)
			if err != nil {
				t.Errorf("Stream request failed: %v", err)
				return
			}
			resp.Body.Close()
		}()
	}
	wg.Wait()
	duration := time.Since(start)
	fmt.Printf("Finished %d concurrent requests in %v\n", concurrentRequests*2, duration)
}

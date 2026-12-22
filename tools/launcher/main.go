// TBL launcher: serves the built web app from inside this exe and opens it in
// Chrome (or Edge) as an app window. Close this console window to stop it.
package main

import (
	"embed"
	"fmt"
	"io/fs"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"
)

//go:embed all:web
var embedded embed.FS

const port = 7718

func main() {
	fmt.Println("TBL - team-based learning")
	fmt.Println("---------------------")

	web, err := fs.Sub(embedded, "web")
	if err != nil {
		fmt.Println("Cannot read the embedded app:", err)
		waitExit()
		return
	}

	ln, err := net.Listen("tcp", fmt.Sprintf("127.0.0.1:%d", port))
	if err != nil {
		fmt.Printf("Port %d is already in use. TBL may already be running - open http://127.0.0.1:%d/ in Chrome.\n", port, port)
		waitExit()
		return
	}

	var bridgeHandler http.Handler = http.FileServer(http.FS(web))
	if b, err := openBridge(); err == nil {
		bridgeHandler = apiHandler(bridgeHandler, b)
		fmt.Println("Database:", b.path)
	} else {
		fmt.Println("Note: no database bridge -", err)
	}
	handler := bridgeHandler
	srv := &http.Server{
		Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			// Cross-origin isolation lets the database engine use shared memory.
			w.Header().Set("Cross-Origin-Opener-Policy", "same-origin")
			w.Header().Set("Cross-Origin-Embedder-Policy", "require-corp")
			w.Header().Set("Cache-Control", "no-store")
			if strings.HasSuffix(r.URL.Path, ".wasm") {
				w.Header().Set("Content-Type", "application/wasm")
			}
			handler.ServeHTTP(w, r)
		}),
	}
	go func() {
		_ = srv.Serve(ln)
	}()

	url := fmt.Sprintf("http://127.0.0.1:%d/", port)
	fmt.Println("Address:", url)
	fmt.Println("Your data stays on this PC, inside tbl.db.")
	fmt.Println()
	fmt.Println("Leave this window open while you work. Close it to stop TBL.")
	openBrowser(url)

	// Keep serving until the console window is closed.
	select {}
}

func waitExit() {
	fmt.Println("Press Enter to close.")
	var b [1]byte
	_, _ = os.Stdin.Read(b[:])
}

func openBrowser(url string) {
	candidates := []string{
		filepath.Join(os.Getenv("ProgramFiles"), `Google\Chrome\Application\chrome.exe`),
		filepath.Join(os.Getenv("ProgramFiles(x86)"), `Google\Chrome\Application\chrome.exe`),
		filepath.Join(os.Getenv("LocalAppData"), `Google\Chrome\Application\chrome.exe`),
		filepath.Join(os.Getenv("ProgramFiles(x86)"), `Microsoft\Edge\Application\msedge.exe`),
		filepath.Join(os.Getenv("ProgramFiles"), `Microsoft\Edge\Application\msedge.exe`),
	}
	for _, c := range candidates {
		if c == "" {
			continue
		}
		if _, err := os.Stat(c); err == nil {
			cmd := exec.Command(c, "--app="+url, "--window-size=1500,950")
			cmd.Stdout = nil
			cmd.Stderr = nil
			if err := cmd.Start(); err == nil {
				go func() { time.Sleep(2 * time.Second); _ = cmd.Wait() }()
				return
			}
		}
	}
	_ = exec.Command("rundll32", "url.dll,FileProtocolHandler", url).Start()
}

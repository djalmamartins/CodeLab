package main

import (
	"context"
	"crypto/rand"
	_ "embed"
	"encoding/hex"
	"encoding/json"
	"net"
	"net/http"
	"strings"
	"time"

	"github.com/djalmamartins/codelab/connect/internal/core"
)

//go:embed assets/panel.html
var panelHTML []byte

//go:embed assets/icon.png
var iconPNG []byte

// startPanel abre o painel só em 127.0.0.1, numa porta qualquer, com uma chave aleatória no endereço.
// Sem a chave nada responde: outro programa ou site não consegue parear nem mexer no hosts.
func startPanel(ctx context.Context, backend Backend, device string) (string, error) {
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return "", err
	}
	buf := make([]byte, 16)
	_, _ = rand.Read(buf)
	key := hex.EncodeToString(buf)
	prefix := "/" + key
	addr := listener.Addr().String()

	mux := http.NewServeMux()
	mux.HandleFunc(prefix+"/", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		w.Write(panelHTML)
	})
	mux.HandleFunc(prefix+"/icon.png", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "image/png")
		w.Write(iconPNG)
	})
	mux.HandleFunc(prefix+"/api/state", func(w http.ResponseWriter, r *http.Request) {
		st, err := backend.Status()
		if err != nil {
			fail(w, err.Error())
			return
		}
		reply(w, map[string]any{"status": st, "version": Version, "device": device})
	})
	mux.HandleFunc(prefix+"/api/pair", func(w http.ResponseWriter, r *http.Request) {
		var body struct {
			Address string `json:"address"`
			Port    int    `json:"port"`
			Code    string `json:"code"`
		}
		if !post(w, r, &body) {
			return
		}
		if err := backend.Pair(body.Address, body.Port, body.Code); err != nil {
			fail(w, err.Error())
			return
		}
		reply(w, map[string]any{"ok": true})
	})
	mux.HandleFunc(prefix+"/api/forget", func(w http.ResponseWriter, r *http.Request) {
		var body struct {
			Name string `json:"name"`
		}
		if !post(w, r, &body) {
			return
		}
		if err := backend.Forget(body.Name); err != nil {
			fail(w, err.Error())
			return
		}
		reply(w, map[string]any{"ok": true})
	})
	mux.HandleFunc(prefix+"/api/rescan", func(w http.ResponseWriter, r *http.Request) {
		var body struct{}
		if !post(w, r, &body) {
			return
		}
		_ = backend.Rescan()
		reply(w, map[string]any{"ok": true})
	})
	mux.HandleFunc(prefix+"/api/update", func(w http.ResponseWriter, r *http.Request) {
		var body struct{}
		if !post(w, r, &body) {
			return
		}
		if err := backend.InstallUpdate(); err != nil {
			fail(w, err.Error())
			return
		}
		reply(w, map[string]any{"ok": true})
	})
	mux.HandleFunc(prefix+"/api/remote", func(w http.ResponseWriter, r *http.Request) {
		var body remoteRequest
		if !post(w, r, &body) {
			return
		}
		if err := backend.SetRemote(body.On, body.Logout); err != nil {
			fail(w, err.Error())
			return
		}
		reply(w, map[string]any{"ok": true})
	})
	icons := core.NewFaviconCache()
	mux.HandleFunc(prefix+"/api/icon", func(w http.ResponseWriter, r *http.Request) {
		site := r.URL.Query().Get("u")
		if !knownSite(backend, site) {
			http.NotFound(w, r)
			return
		}
		ctx, cancel := context.WithTimeout(r.Context(), 10*time.Second)
		defer cancel()
		icon, err := icons.Get(ctx, site)
		if err != nil {
			http.NotFound(w, r)
			return
		}
		w.Header().Set("Content-Type", icon.Type)
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'; sandbox")
		w.Header().Set("Cache-Control", "private, max-age=600")
		w.Write(icon.Data)
	})
	mux.HandleFunc(prefix+"/api/open", func(w http.ResponseWriter, r *http.Request) {
		var body struct {
			URL string `json:"url"`
		}
		if !post(w, r, &body) {
			return
		}
		if strings.HasPrefix(body.URL, "http://") || strings.HasPrefix(body.URL, "https://") {
			openURL(body.URL)
		}
		reply(w, map[string]any{"ok": true})
	})

	server := &http.Server{
		Handler:           guard(addr, mux),
		ReadHeaderTimeout: 5 * time.Second,
	}
	go server.Serve(listener)
	go func() {
		<-ctx.Done()
		server.Close()
	}()
	return "http://" + addr + prefix + "/", nil
}

// knownSite: só busca ícone dos endereços que o Mac liberou, nunca um endereço qualquer.
func knownSite(backend Backend, site string) bool {
	if site == "" {
		return false
	}
	st, err := backend.Status()
	if err != nil {
		return false
	}
	for _, srv := range st.Servers {
		for _, p := range srv.Projects {
			if p.URL == site {
				return true
			}
			for _, sub := range p.Subdomains {
				if sub == site {
					return true
				}
			}
		}
	}
	return false
}

// guard recusa pedidos com Host trocado (DNS rebinding) ou vindos de outro site.
func guard(addr string, next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Host != addr {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		if origin := r.Header.Get("Origin"); origin != "" && origin != "http://"+addr {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("X-Frame-Options", "DENY")
		next.ServeHTTP(w, r)
	})
}

func post(w http.ResponseWriter, r *http.Request, into any) bool {
	if r.Method != http.MethodPost || r.Header.Get("Content-Type") != "application/json" {
		http.Error(w, "método", http.StatusMethodNotAllowed)
		return false
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 64<<10)).Decode(into); err != nil {
		fail(w, "pedido inválido")
		return false
	}
	return true
}

func reply(w http.ResponseWriter, v any) {
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(v)
}

func fail(w http.ResponseWriter, msg string) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusBadRequest)
	json.NewEncoder(w).Encode(map[string]string{"error": msg})
}

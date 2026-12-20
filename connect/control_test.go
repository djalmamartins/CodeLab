package main

import (
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/djalmamartins/codelab/connect/internal/core"
)

type memSys struct{ hosts string }

func (m *memSys) ReadHosts() (string, error) { return m.hosts, nil }
func (m *memSys) WriteHosts(c string) error  { m.hosts = c; return nil }
func (m *memSys) FlushDNS()                  {}
func (m *memSys) InstallCA([]byte) error     { return nil }
func (m *memSys) RemoveCA(string) error      { return nil }

func TestControlRequiresKeyAndHost(t *testing.T) {
	engine := &core.Engine{Sys: &memSys{}, Store: core.Store{Path: filepath.Join(t.TempDir(), "s.json")}}
	ctl := &controlServer{engine: engine, key: "segredo", wake: func() {}}
	h := ctl.handler()

	do := func(method, path, key, host, body string) int {
		req := httptest.NewRequest(method, "http://"+host+path, strings.NewReader(body))
		req.Host = host
		if key != "" {
			req.Header.Set("X-CodeLab-Key", key)
		}
		if body != "" {
			req.Header.Set("Content-Type", "application/json")
		}
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		return rec.Code
	}
	if c := do("GET", "/status", "", controlAddr, ""); c != http.StatusForbidden {
		t.Fatalf("sem chave: %d", c)
	}
	if c := do("GET", "/status", "errada", controlAddr, ""); c != http.StatusForbidden {
		t.Fatalf("chave errada: %d", c)
	}
	if c := do("GET", "/status", "segredo", "evil.example:47802", ""); c != http.StatusForbidden {
		t.Fatalf("host trocado: %d", c)
	}
	if c := do("GET", "/status", "segredo", controlAddr, ""); c != http.StatusOK {
		t.Fatalf("certo: %d", c)
	}

	// Bandeja aberta liga; sem notícia por 90 s, desliga.
	engine.SetActive(false)
	if c := do("POST", "/heartbeat", "segredo", controlAddr, `{"active":true}`); c != http.StatusOK || !engine.Active() {
		t.Fatalf("heartbeat não ligou: %d", c)
	}
	ctl.mu.Lock()
	ctl.lastBeat = time.Now().Add(-2 * heartbeatTimeout)
	ctl.mu.Unlock()
	ctl.mu.Lock()
	alive := ctl.wantsOn && time.Since(ctl.lastBeat) < heartbeatTimeout
	ctl.mu.Unlock()
	engine.SetActive(alive)
	if engine.Active() {
		t.Fatal("deveria desligar sem heartbeat")
	}
	if c := do("POST", "/heartbeat", "segredo", controlAddr, `{"active":false}`); c != http.StatusOK || engine.Active() {
		t.Fatal("Sair deveria desligar")
	}
}

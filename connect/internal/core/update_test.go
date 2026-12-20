package core

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
)

func TestNewerVersion(t *testing.T) {
	cases := []struct {
		a, b string
		want bool
	}{
		{"2.4.1", "2.4.0", true}, {"2.4.10", "2.4.9", true}, {"2.5", "2.4.9", true},
		{"2.4.0", "2.4.0", false}, {"2.3.9", "2.4.0", false}, {"2.5.0", "dev", false}, {"x", "2.4.0", false},
	}
	for _, c := range cases {
		if got := NewerVersion(c.a, c.b); got != c.want {
			t.Errorf("NewerVersion(%s, %s) = %v", c.a, c.b, got)
		}
	}
}

func TestCheckAndDownloadUpdate(t *testing.T) {
	exe := []byte("MZ novo exe")
	sum := sha256.Sum256(exe)
	digest := "sha256:" + hex.EncodeToString(sum[:])
	var srv *httptest.Server
	srv = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/latest":
			fmt.Fprintf(w, `{"tag_name":"v2.5.0","assets":[
				{"name":"CodeLab-2.5.0.dmg","browser_download_url":"%[1]s/dmg","digest":"sha256:00"},
				{"name":"CodeLabConnect-2.5.0-windows-amd64.exe","browser_download_url":"%[1]s/exe","digest":"%[2]s","size":%[3]d}]}`,
				srv.URL, digest, len(exe))
		case "/exe":
			w.Write(exe)
		case "/bad":
			w.Write([]byte("outro"))
		}
	}))
	defer srv.Close()
	old := DownloadPrefix
	DownloadPrefix = srv.URL
	defer func() { DownloadPrefix = old }()
	ctx := context.Background()

	u, err := CheckUpdate(ctx, srv.Client(), srv.URL+"/latest", "2.4.0", "amd64")
	if err != nil || u == nil || u.Version != "2.5.0" {
		t.Fatalf("update = %+v, %v", u, err)
	}
	if none, err := CheckUpdate(ctx, srv.Client(), srv.URL+"/latest", "2.5.0", "amd64"); none != nil || err != nil {
		t.Fatalf("já atualizado: %+v %v", none, err)
	}
	if none, _ := CheckUpdate(ctx, srv.Client(), srv.URL+"/latest", "2.4.0", "arm64"); none != nil {
		t.Fatal("sem .exe para arm64 nessa release")
	}
	DownloadPrefix = "https://github.com/"
	if _, err := CheckUpdate(ctx, srv.Client(), srv.URL+"/latest", "2.4.0", "amd64"); err == nil {
		t.Fatal("deveria recusar download de outro endereço")
	}
	DownloadPrefix = srv.URL

	dest := filepath.Join(t.TempDir(), "new.exe")
	var last float64
	if err := DownloadUpdate(ctx, srv.Client(), u, dest, func(f float64) { last = f }); err != nil {
		t.Fatal(err)
	}
	if last != 1 {
		t.Fatalf("progresso final = %v", last)
	}
	if data, _ := os.ReadFile(dest); string(data) != string(exe) {
		t.Fatal("conteúdo errado")
	}
	u.URL = srv.URL + "/bad"
	if err := DownloadUpdate(ctx, srv.Client(), u, dest, nil); err == nil {
		t.Fatal("SHA-256 diferente deveria falhar")
	}
	if _, err := os.Stat(dest); !os.IsNotExist(err) {
		t.Fatal("arquivo ruim deveria ser apagado")
	}
}

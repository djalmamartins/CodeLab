package core

import (
	"context"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"testing"
)

var pngBytes = []byte("\x89PNG\r\n\x1a\n0000IHDR")

func TestIconLinksPrefersSVGThenLargest(t *testing.T) {
	page, _ := url.Parse("https://cartilha.lab/escola/")
	html := []byte(`<head>
	<link rel="stylesheet" href="/x.css">
	<link rel="icon" href="/fav-16.png" sizes="16x16">
	<LINK REL='shortcut icon' HREF='img/fav.ico'>
	<link rel="icon" type="image/png" sizes="32x32 192x192" href="/fav-192.png?v=2&amp;x=1">
	<link rel="icon" href="/logo.svg" type="image/svg+xml">
	</head>`)
	got := IconLinks(html, page)
	want := []string{"https://cartilha.lab/logo.svg", "https://cartilha.lab/fav-192.png?v=2&x=1",
		"https://cartilha.lab/fav-16.png", "https://cartilha.lab/escola/img/fav.ico"}
	if len(got) != len(want) {
		t.Fatalf("got %v", got)
	}
	for i := range want {
		if got[i].String() != want[i] {
			t.Errorf("%d: got %s want %s", i, got[i], want[i])
		}
	}
}

// Cliente que manda qualquer *.lab para o servidor de teste.
func labClient(srv *httptest.Server) *FaviconCache {
	c := NewFaviconCache()
	addr := srv.Listener.Addr().String()
	c.Client.Transport = &http.Transport{DialContext: func(ctx context.Context, network, _ string) (net.Conn, error) {
		return (&net.Dialer{}).DialContext(ctx, network, addr)
	}}
	return c
}

func TestFaviconFromPageAndFallback(t *testing.T) {
	hits := 0
	mux := http.NewServeMux()
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		if r.Host == "cartilha.lab" {
			w.Write([]byte(`<html><head><link rel="icon" href="/img/icon.png"></head></html>`))
			return
		}
		w.Write([]byte("<html>sem ícone</html>"))
	})
	mux.HandleFunc("/img/icon.png", func(w http.ResponseWriter, r *http.Request) { hits++; w.Write(pngBytes) })
	mux.HandleFunc("/favicon.ico", func(w http.ResponseWriter, r *http.Request) {
		if r.Host == "erp.cartilha.lab" {
			w.Write([]byte{0, 0, 1, 0, 1, 0})
			return
		}
		w.Write([]byte("<html>404 bonito com 200</html>"))
	})
	srv := httptest.NewServer(mux)
	defer srv.Close()
	c := labClient(srv)
	ctx := context.Background()

	icon, err := c.Get(ctx, "http://cartilha.lab/qualquer")
	if err != nil || icon.Type != "image/png" {
		t.Fatalf("cartilha: %v %v", icon, err)
	}
	c.Get(ctx, "http://cartilha.lab")
	if hits != 1 {
		t.Errorf("devia usar o cache, buscou %d vezes", hits)
	}
	if icon, err := c.Get(ctx, "http://erp.cartilha.lab"); err != nil || icon.Type != "image/x-icon" {
		t.Errorf("erp: %v %v", icon, err)
	}
	if _, err := c.Get(ctx, "http://docs.cartilha.lab"); err == nil {
		t.Error("HTML não é ícone")
	}
	if _, err := c.Get(ctx, "http://example.com"); err == nil {
		t.Error("fora do .lab não pode")
	}
}

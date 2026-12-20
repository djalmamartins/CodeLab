package core

import (
	"bytes"
	"context"
	"encoding/base64"
	"errors"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"
)

// Favicon: ícone do site de um projeto, para o painel mostrar no lugar da letra.
type Favicon struct {
	Type string
	Data []byte
}

// FaviconCache busca o ícone dos sites (pela página: <link rel="icon">, senão /favicon.ico) e guarda por um tempo.
// Só busca endereços .lab: o painel não vira um jeito de abrir qualquer site.
type FaviconCache struct {
	Client *http.Client
	TTL    time.Duration

	mu    sync.Mutex
	items map[string]faviconEntry
}

type faviconEntry struct {
	icon *Favicon
	at   time.Time
}

const (
	maxPageBytes = 512 << 10
	maxIconBytes = 256 << 10
)

var errNoIcon = errors.New("o site não tem ícone")

func NewFaviconCache() *FaviconCache {
	return &FaviconCache{
		Client: &http.Client{
			Timeout:   6 * time.Second,
			Transport: &http.Transport{Proxy: nil},
			// Segue redirecionamento só dentro do .lab.
			CheckRedirect: func(req *http.Request, via []*http.Request) error {
				if len(via) >= 5 || !isLabHost(req.URL) {
					return http.ErrUseLastResponse
				}
				return nil
			},
		},
		TTL:   10 * time.Minute,
		items: map[string]faviconEntry{},
	}
}

func isLabHost(u *url.URL) bool {
	if u == nil || (u.Scheme != "http" && u.Scheme != "https") {
		return false
	}
	host := strings.ToLower(u.Hostname())
	return strings.HasSuffix(host, ".lab")
}

// Get devolve o ícone do site (nil quando não tem). Falhas também ficam guardadas, para não repetir a cada 3 s.
func (c *FaviconCache) Get(ctx context.Context, site string) (*Favicon, error) {
	page, err := url.Parse(site)
	if err != nil || !isLabHost(page) {
		return nil, errors.New("endereço inválido")
	}
	key := page.Scheme + "://" + strings.ToLower(page.Host)
	c.mu.Lock()
	if e, ok := c.items[key]; ok && time.Since(e.at) < c.TTL {
		c.mu.Unlock()
		if e.icon == nil {
			return nil, errNoIcon
		}
		return e.icon, nil
	}
	c.mu.Unlock()

	icon := c.fetch(ctx, page)
	c.mu.Lock()
	c.items[key] = faviconEntry{icon: icon, at: time.Now()}
	c.mu.Unlock()
	if icon == nil {
		return nil, errNoIcon
	}
	return icon, nil
}

func (c *FaviconCache) fetch(ctx context.Context, page *url.URL) *Favicon {
	base := &url.URL{Scheme: page.Scheme, Host: page.Host, Path: "/"}
	var candidates []*url.URL
	if body, final, err := c.download(ctx, base, maxPageBytes); err == nil {
		candidates = IconLinks(body, final)
	}
	candidates = append(candidates, base.ResolveReference(&url.URL{Path: "/favicon.ico"}))
	for _, u := range candidates {
		if !isLabHost(u) && u.Scheme != "data" {
			continue
		}
		if u.Scheme == "data" {
			if icon := decodeDataURL(u.String()); icon != nil {
				return icon
			}
			continue
		}
		data, _, err := c.download(ctx, u, maxIconBytes)
		if err != nil || len(data) == 0 {
			continue
		}
		if kind := imageType(data, u.Path); kind != "" {
			return &Favicon{Type: kind, Data: data}
		}
	}
	return nil
}

func (c *FaviconCache) download(ctx context.Context, u *url.URL, limit int64) ([]byte, *url.URL, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u.String(), nil)
	if err != nil {
		return nil, nil, err
	}
	req.Header.Set("User-Agent", "CodeLabConnect")
	resp, err := c.Client.Do(req)
	if err != nil {
		return nil, nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, nil, errors.New(resp.Status)
	}
	data, err := io.ReadAll(io.LimitReader(resp.Body, limit+1))
	if err != nil {
		return nil, nil, err
	}
	if int64(len(data)) > limit {
		if limit == maxIconBytes {
			return nil, nil, errors.New("ícone grande demais")
		}
		data = data[:limit] // página grande: o <head> já veio
	}
	return data, resp.Request.URL, nil
}

var (
	linkTag  = regexp.MustCompile(`(?is)<link\b[^>]*>`)
	attrExpr = regexp.MustCompile(`(?is)([a-z-]+)\s*=\s*("([^"]*)"|'([^']*)'|([^\s>]+))`)
)

// IconLinks lê os <link rel="icon"> da página, o melhor primeiro: SVG, depois o maior PNG, depois o resto.
func IconLinks(html []byte, page *url.URL) []*url.URL {
	type found struct {
		u     *url.URL
		score int
	}
	var list []found
	for _, tag := range linkTag.FindAll(html, -1) {
		attrs := map[string]string{}
		for _, m := range attrExpr.FindAllSubmatch(tag, -1) {
			value := string(m[3]) + string(m[4]) + string(m[5])
			attrs[strings.ToLower(string(m[1]))] = strings.TrimSpace(value)
		}
		rel := " " + strings.ToLower(attrs["rel"]) + " "
		if !strings.Contains(rel, " icon ") && !strings.Contains(rel, "apple-touch-icon") {
			continue
		}
		href := attrs["href"]
		if href == "" {
			continue
		}
		ref, err := url.Parse(htmlUnescape(href))
		if err != nil {
			continue
		}
		u := page.ResolveReference(ref)
		score := 10
		kind := strings.ToLower(attrs["type"])
		switch {
		case strings.Contains(kind, "svg") || strings.HasSuffix(strings.ToLower(u.Path), ".svg"):
			score = 1000
		case strings.Contains(rel, "apple-touch-icon"):
			score = 180
		default:
			if size := largestSize(attrs["sizes"]); size > 0 {
				score = size
			} else if strings.HasSuffix(strings.ToLower(u.Path), ".png") {
				score = 32
			}
		}
		list = append(list, found{u, score})
	}
	// Ordem estável: maior pontuação primeiro.
	for i := 1; i < len(list); i++ {
		for j := i; j > 0 && list[j].score > list[j-1].score; j-- {
			list[j], list[j-1] = list[j-1], list[j]
		}
	}
	out := make([]*url.URL, 0, len(list))
	for _, f := range list {
		out = append(out, f.u)
	}
	return out
}

func largestSize(sizes string) int {
	best := 0
	for _, s := range strings.Fields(strings.ToLower(sizes)) {
		if s == "any" {
			return 512
		}
		if w, _, ok := strings.Cut(s, "x"); ok {
			if n, err := strconv.Atoi(w); err == nil && n > best {
				best = n
			}
		}
	}
	return best
}

func htmlUnescape(s string) string {
	return strings.NewReplacer("&amp;", "&", "&#38;", "&", "&quot;", `"`, "&#39;", "'").Replace(s)
}

// imageType confere pelo conteúdo que é mesmo uma imagem (nunca HTML de erro com 200).
func imageType(data []byte, path string) string {
	switch {
	case bytes.HasPrefix(data, []byte("\x89PNG\r\n\x1a\n")):
		return "image/png"
	case bytes.HasPrefix(data, []byte{0, 0, 1, 0}):
		return "image/x-icon"
	case bytes.HasPrefix(data, []byte("GIF8")):
		return "image/gif"
	case bytes.HasPrefix(data, []byte{0xff, 0xd8, 0xff}):
		return "image/jpeg"
	case len(data) > 12 && string(data[:4]) == "RIFF" && string(data[8:12]) == "WEBP":
		return "image/webp"
	}
	head := strings.ToLower(string(data[:min(len(data), 512)]))
	if strings.Contains(head, "<svg") && !strings.Contains(head, "<html") {
		return "image/svg+xml"
	}
	return ""
}

func decodeDataURL(s string) *Favicon {
	meta, payload, ok := strings.Cut(strings.TrimPrefix(s, "data:"), ",")
	if !ok || !strings.HasSuffix(meta, ";base64") {
		return nil
	}
	data, err := base64.StdEncoding.DecodeString(payload)
	if err != nil || len(data) > maxIconBytes {
		return nil
	}
	if kind := imageType(data, ""); kind != "" {
		return &Favicon{Type: kind, Data: data}
	}
	return nil
}

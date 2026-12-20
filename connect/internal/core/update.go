package core

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"strconv"
	"strings"
)

// Atualização automática: o serviço consulta as versões publicadas no GitHub (só as estáveis),
// baixa o .exe da arquitetura deste computador e só aceita o arquivo se o SHA-256 bater com o
// que o GitHub informa. Sem SHA-256, não atualiza.

// ReleasesURL é a última versão publicada do CodeLab (o mesmo lugar de onde o Mac se atualiza).
const ReleasesURL = "https://api.github.com/repos/djalmamartins/CodeLab/releases/latest"

// DownloadPrefix: só baixa de releases do GitHub (os testes trocam pelo servidor local).
var DownloadPrefix = "https://github.com/djalmamartins/CodeLab/releases/download/"

// MaxUpdateSize limita o download (o .exe tem uns 8 MB).
const MaxUpdateSize = 64 << 20

type Update struct {
	Version string
	URL     string
	SHA256  string
	Size    int64
}

// UpdateAssetName é o nome do .exe na release (o mesmo de scripts/build-connect.sh).
func UpdateAssetName(version, arch string) string {
	return fmt.Sprintf("CodeLabConnect-%s-windows-%s.exe", version, arch)
}

// CheckUpdate devolve a versão nova, ou nil quando já está na mais recente (ou a release não tem
// o .exe deste computador).
func CheckUpdate(ctx context.Context, client *http.Client, url, current, arch string) (*Update, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("Accept", "application/vnd.github+json")
	req.Header.Set("User-Agent", "CodeLab-Connect-Updater")
	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("GitHub respondeu %d", resp.StatusCode)
	}
	var release struct {
		Tag    string `json:"tag_name"`
		Assets []struct {
			Name   string `json:"name"`
			URL    string `json:"browser_download_url"`
			Digest string `json:"digest"`
			Size   int64  `json:"size"`
		} `json:"assets"`
	}
	if err := json.NewDecoder(io.LimitReader(resp.Body, 4<<20)).Decode(&release); err != nil {
		return nil, err
	}
	version := strings.TrimPrefix(release.Tag, "v")
	if !NewerVersion(version, current) {
		return nil, nil
	}
	want := UpdateAssetName(version, arch)
	for _, a := range release.Assets {
		if a.Name != want {
			continue
		}
		sum, ok := strings.CutPrefix(strings.ToLower(a.Digest), "sha256:")
		if !ok || len(sum) != 64 {
			return nil, errors.New("a versão nova não tem SHA-256 publicado; atualização ignorada")
		}
		if !strings.HasPrefix(a.URL, DownloadPrefix) {
			return nil, errors.New("endereço de download inesperado")
		}
		return &Update{Version: version, URL: a.URL, SHA256: sum, Size: a.Size}, nil
	}
	return nil, nil
}

// DownloadUpdate grava o .exe em dest e confere o SHA-256. Se não bater, apaga e devolve erro.
// progress (opcional) recebe a fração baixada, de 0 a 1.
func DownloadUpdate(ctx context.Context, client *http.Client, u *Update, dest string, progress func(float64)) error {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u.URL, nil)
	if err != nil {
		return err
	}
	req.Header.Set("User-Agent", "CodeLab-Connect-Updater")
	resp, err := client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return fmt.Errorf("download respondeu %d", resp.StatusCode)
	}
	f, err := os.OpenFile(dest, os.O_CREATE|os.O_TRUNC|os.O_WRONLY, 0o644)
	if err != nil {
		return err
	}
	hash := sha256.New()
	total := u.Size
	if total <= 0 {
		total = resp.ContentLength
	}
	counter := &progressWriter{total: total, report: progress}
	n, err := io.Copy(io.MultiWriter(f, hash, counter), io.LimitReader(resp.Body, MaxUpdateSize+1))
	if closeErr := f.Close(); err == nil {
		err = closeErr
	}
	switch {
	case err != nil:
	case n > MaxUpdateSize:
		err = errors.New("arquivo grande demais")
	case hex.EncodeToString(hash.Sum(nil)) != u.SHA256:
		err = errors.New("o arquivo baixado não confere com o SHA-256 publicado")
	}
	if err != nil {
		_ = os.Remove(dest)
	}
	return err
}

// NewerVersion: a > b, comparando 2.4.10 > 2.4.9. "dev" nunca atualiza nem é atualizada.
func NewerVersion(a, b string) bool {
	pa, okA := parseVersion(a)
	pb, okB := parseVersion(b)
	if !okA || !okB {
		return false
	}
	for i := 0; i < 3; i++ {
		if pa[i] != pb[i] {
			return pa[i] > pb[i]
		}
	}
	return false
}

func parseVersion(v string) ([3]int, bool) {
	var out [3]int
	parts := strings.Split(strings.TrimPrefix(v, "v"), ".")
	if len(parts) < 1 || len(parts) > 3 {
		return out, false
	}
	for i, p := range parts {
		n, err := strconv.Atoi(p)
		if err != nil || n < 0 {
			return out, false
		}
		out[i] = n
	}
	return out, true
}

type progressWriter struct {
	done, total int64
	report      func(float64)
}

func (p *progressWriter) Write(b []byte) (int, error) {
	p.done += int64(len(b))
	if p.report != nil && p.total > 0 {
		f := float64(p.done) / float64(p.total)
		if f > 1 {
			f = 1
		}
		p.report(f)
	}
	return len(b), nil
}

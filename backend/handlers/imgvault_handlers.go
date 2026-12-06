package handlers

import (
	"bytes"
	"fmt"
	"io"
	"net/http"
	"regexp"
	"time"

	"github.com/gofiber/fiber/v2"
)

// ImgVaultHandlers proxies image requests to the imgvault service so the
// storefront never talks to imgvault directly (single trusted ingress).
// Reads are public in MediaVault and are proxied without a token. Uploads are
// authenticated by MediaVault against userbrew's JWKS, so the backend forwards
// the caller's bearer token (the caller's identity/sub is preserved).
type ImgVaultHandlers struct {
	imgVaultURL string
}

func NewImgVaultHandlers(imgVaultURL string) *ImgVaultHandlers {
	return &ImgVaultHandlers{imgVaultURL: imgVaultURL}
}

// ImgVaultFileProxy proxies GET {imgvault}/api/v1/images/:id/file.
func (h *ImgVaultHandlers) ImgVaultFileProxy(c *fiber.Ctx) error {
	id := c.Params("id")
	if !isUUID(id) {
		return c.Status(fiber.StatusBadRequest).JSON(fiber.Map{
			"error": "invalid image id",
		})
	}

	target := fmt.Sprintf("%s/api/v1/images/%s/file", h.imgVaultURL, id)
	return h.proxyFile(c, target)
}

// ImgVaultVariantProxy proxies GET {imgvault}/api/v1/images/:id/variant/:variant.
func (h *ImgVaultHandlers) ImgVaultVariantProxy(c *fiber.Ctx) error {
	id := c.Params("id")
	if !isUUID(id) {
		return c.Status(fiber.StatusBadRequest).JSON(fiber.Map{
			"error": "invalid image id",
		})
	}

	variant := c.Params("variant")
	if !isKnownVariant(variant) {
		return c.Status(fiber.StatusBadRequest).JSON(fiber.Map{
			"error": "unknown variant",
		})
	}

	target := fmt.Sprintf("%s/api/v1/images/%s/variant/%s", h.imgVaultURL, id, variant)
	return h.proxyFile(c, target)
}

func isKnownVariant(variant string) bool {
	switch variant {
	case "thumbnail", "card", "hero", "icon":
		return true
	}
	return false
}

// proxyFile streams the bytes of a validated imgvault target to the caller.
func (h *ImgVaultHandlers) proxyFile(c *fiber.Ctx, target string) error {
	resp, err := h.doRequest(c, http.MethodGet, target, nil)
	if err != nil {
		return c.Status(fiber.StatusServiceUnavailable).JSON(fiber.Map{
			"error": "image service unavailable",
		})
	}
	defer resp.Body.Close()

	if resp.StatusCode == http.StatusNotFound {
		return c.Status(fiber.StatusNotFound).JSON(fiber.Map{
			"error": "image not found",
		})
	}
	if resp.StatusCode >= 400 {
		return c.Status(resp.StatusCode).JSON(fiber.Map{
			"error": fmt.Sprintf("image service error: %d", resp.StatusCode),
		})
	}

	c.Set("Content-Type", resp.Header.Get("Content-Type"))
	c.Set("Cache-Control", "public, max-age=3600")
	c.Status(resp.StatusCode)
	_, err = io.Copy(c.Response().BodyWriter(), resp.Body)
	if err != nil {
		return c.Status(fiber.StatusInternalServerError).JSON(fiber.Map{
			"error": "error streaming image",
		})
	}
	return nil
}

// ImgVaultUploadProxy proxies POST {imgvault}/api/v1/upload, forwarding the
// multipart form body (file) as-is.
func (h *ImgVaultHandlers) ImgVaultUploadProxy(c *fiber.Ctx) error {
	target := fmt.Sprintf("%s/api/v1/upload", h.imgVaultURL)
	body := c.Request().Body()
	resp, err := h.doRequest(c, http.MethodPost, target, body)
	if err != nil {
		return c.Status(fiber.StatusServiceUnavailable).JSON(fiber.Map{
			"error": "image upload service unavailable",
		})
	}
	defer resp.Body.Close()

	c.Set("Content-Type", resp.Header.Get("Content-Type"))
	c.Status(resp.StatusCode)
	_, err = io.Copy(c.Response().BodyWriter(), resp.Body)
	if err != nil {
		return c.Status(fiber.StatusInternalServerError).JSON(fiber.Map{
			"error": "error streaming upload response",
		})
	}
	return nil
}

// doRequest builds and sends a proxied request to imgvault, copying the
// caller's content-type (so multipart uploads keep their boundary) and
// attaching the backend's client_credentials token (or break-glass API key).
func (h *ImgVaultHandlers) doRequest(c *fiber.Ctx, method, target string, body []byte) (*http.Response, error) {
	client := &http.Client{Timeout: 30 * time.Second}

	req, err := http.NewRequestWithContext(c.UserContext(), method, target, nil)
	if err != nil {
		return nil, err
	}

	if body != nil {
		req.Body = io.NopCloser(bytes.NewReader(body))
	}

	// Forward the caller's content type (preserves multipart boundary on upload)
	if ct := c.Get("Content-Type"); ct != "" {
		req.Header.Set("Content-Type", ct)
	}
	req.Header.Set("User-Agent", "MercadoMio-Backend/1.0")

	// Forward the caller's bearer token to MediaVault. MediaVault validates it
	// against userbrew's JWKS (A0), so the caller's identity (`sub`) is
	// preserved and stored as `user_id` on the uploaded image.
	if auth := c.Get("Authorization"); auth != "" {
		req.Header.Set("Authorization", auth)
	}

	return client.Do(req)
}

func isUUID(s string) bool {
	return regexp.MustCompile(`^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$`).MatchString(s)
}

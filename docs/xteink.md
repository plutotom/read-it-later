# Read It Later on Xteink

Use [CrossPoint](https://github.com/crosspoint-reader/crosspoint-reader/blob/develop/USER_GUIDE.md) with OPDS support. The reader downloads books when you select them. Connecting to Wi-Fi alone does not start a sync.

## Set up once

1. In Read It Later API key settings choose **Xteink / OPDS**, label the device, and generate a key. Copy it while it is visible. Keep it out of URLs and screenshots.
2. In CrossPoint save your home Wi-Fi. For travel, enable Personal Hotspot and Maximize Compatibility on your iPhone and save that network too.
3. Under **Settings → Connectivity → OPDS Servers** add **Read It Later**. Enter your HTTPS site address followed by `/api/opds`, username `xteink`, and the full generated key as the password.
4. Use trusted networks. Some firmware versions skip TLS certificate verification. The device key grants access to queued articles only. Revoke the key in API key settings if you lose the device and create a replacement when needed.

## Read offline

Choose **Send to Xteink** in an article menu or add the exact tag `xteink`. Open the catalog over Wi-Fi. Choose one article or **Read It Later — All queued articles** for a single EPUB with a chapter per article. Wait for the download to finish before disconnecting. A refreshed digest may replace the previous file or require removing the old copy, depending on firmware filename settings.

The catalog includes archived and read articles, newest saved first. Downloads leave the queue intact. **Remove from Xteink** removes the tag and stops future downloads of that article. Files already downloaded stay on the device.

The digest includes up to 100 articles with a combined HTML limit of 4,000,000 bytes. Each download has the same output byte limit. If the queue is too large, download individually or remove articles. If extraction failed, re-extract the affected article or remove it from the queue. Images use available alt text. PDFs need extracted text.

## MCP

Use a separate Read It Later write key for MCP. Use `send_to_xteink` or `remove_from_xteink` with an article ID, or pass `tags: ["xteink"]` to `add_article`. Use `list_xteink_queue` with optional limit and cursor to inspect the queue. A successful queue action confirms availability for download. The reader sends no delivery receipt.

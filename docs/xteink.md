# Read It Later on Xteink

If your stock Xteink has an OPDS Servers option, start there. [CrossPoint](https://github.com/crosspoint-reader/crosspoint-reader/blob/develop/USER_GUIDE.md) is optional. Your firmware must support OPDS 1.x, EPUB downloads and HTTP Basic authentication. The reader downloads books when you select them. Connecting to Wi-Fi alone does not start a sync.

## Paper Drive on iPhone

1. In the library or reader, choose **Add to Xteink** from the article menu. The article needs to have synced with your account. Adding and removing items requires an internet connection. Local iPhone tags are separate.
2. Choose **Set up reader**. You can also open the book icon in the library toolbar or **Settings → E-readers → Xteink**.
3. Choose **Create device password**. On the Xteink, join Wi-Fi, add an OPDS server, and enter the name, address, account and password shown on the phone. New passwords have 16 lowercase letters. Existing passwords still work. To switch, choose **Manage device → Manage password → Replace password**, then update the password on your Xteink. The password is visible only during setup. A localhost demo address is for simulator testing only.
4. Save the server on the Xteink, then open **Paper Drive** in its OPDS library. Keep **Verify your connection** open on the iPhone. It checks automatically for up to three minutes. If the connection isn’t confirmed, follow the checklist and tap **Check again**. Once connected, tap **View reading list**. Confirmation means the reader authenticated, not that a book finished downloading.
5. Choose one article or the collection on the reader. To change a password or revoke access, choose **Manage device → Manage password**. Both actions immediately invalidate the previous password. Your list and downloaded copies remain.

## Alternative setup on the web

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

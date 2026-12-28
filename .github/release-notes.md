Download Kiln.zip, unzip it, drag Kiln into Applications and open it.

**macOS will block it the first time.** Kiln is self-signed, not signed through the Apple Developer Program. To allow it once:

1. Open Kiln. When the warning appears, click **Done**.
2. Go to Apple menu > **System Settings** > **Privacy & Security**.
3. Scroll to **Security** and click **Open Anyway** next to the Kiln message.
4. Enter your password or use Touch ID, then click **Open Anyway** again.

Terminal alternative: `xattr -dr com.apple.quarantine /Applications/Kiln.app`

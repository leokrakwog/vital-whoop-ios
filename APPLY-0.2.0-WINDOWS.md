# Apply VITAL 0.2.0 on Windows

1. Close any editors with the repository open.
2. Extract this archive into the existing `vital-whoop-ios` repository folder and choose **Replace files** when Windows asks. Keep the existing `.git` folder; this archive intentionally does not contain it.
3. Open PowerShell in the repository folder and run:

```powershell
git status
git add -A
git commit -m "Release VITAL 0.2.0"
git push
```

4. Open GitHub Actions and wait for both `Core tests` and `Build unsigned iOS app` to succeed. The iOS job now uses the `xcode-27` GitHub-hosted runner and builds with the iOS 27 SDK.
5. Download the `VITAL-unsigned-IPA` artifact from that successful run. Sign it with Sideloadly as before.

The IPA is still unsigned by CI. Do not remove the currently installed VITAL before installing the updated build; keep the same Apple ID and bundle identifier (`com.vital.personal`) so iOS can update the existing app.

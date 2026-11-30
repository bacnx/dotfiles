// Read chrome/userChrome.css from the profile folder.
user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);

// Ctrl+Tab shows previews of recently used tabs, and Ctrl+Shift+Tab opens the
// "List all tabs" panel. Firefox only binds Ctrl+Shift+Tab to that panel when
// this pref is on.
user_pref("browser.ctrlTab.sortByRecentlyUsed", true);

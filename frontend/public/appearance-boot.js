// Applies the saved Sovo appearance before the first paint, so a dark page
// never flashes white. Kept in sync with src/shared/theme/appearance.ts.
// A plain file (not inline) because the CSP only allows scripts from 'self'.
(function () {
  try {
    var saved = localStorage.getItem('sovo-appearance');
    var dark = saved === 'dark' ||
      (saved !== 'light' && window.matchMedia('(prefers-color-scheme: dark)').matches);
    document.documentElement.dataset.theme = dark ? 'dark' : 'light';
  } catch (error) {
    document.documentElement.dataset.theme = 'light';
  }
})();

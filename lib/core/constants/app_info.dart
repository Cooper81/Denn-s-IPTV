/// Feste Angaben zur App. Die Versionsnummer kommt zur Laufzeit aus dem Build.
abstract final class AppInfo {
  static const name = "Denn's IPTV";
  static const developer = 'Cooper81';
  static const copyright = 'Copyright (c) 2026 Cooper81';

  /// GitHub erlaubt in Repository-Namen weder Apostroph noch Leerzeichen und
  /// macht aus "Denn's IPTV" automatisch "Denn-s-IPTV".
  static const repository = 'Cooper81/Denn-s-IPTV';
  static const repositoryUrl = 'https://github.com/$repository';
  static const latestReleaseApi =
      'https://api.github.com/repos/$repository/releases/latest';
}

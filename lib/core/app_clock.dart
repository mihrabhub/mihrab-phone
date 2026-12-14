/// The app's "now". Store screenshots shift it to a chosen day; in the app the shift stays zero.
Duration appClockShift = Duration.zero;

DateTime appNow() => appClockShift == Duration.zero ? DateTime.now() : DateTime.now().add(appClockShift);

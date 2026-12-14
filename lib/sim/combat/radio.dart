/// The radio (phase 2 "Radio panel"): twelve generic phrases you can send in every scene.
/// Who answers, and what a phrase does, depends on the scene: Bravo team in the raid and
/// the docks, the officers behind the cars in the standoff, dispatch and the units outside
/// in the bank, the chase and the subway. Partners answer with the same phrases.
enum Phrase {
  status('Status'),
  backup('Need backup'),
  cover('Cover me'),
  hold('Hold position'),
  holdFire('Hold fire'),
  weaponsFree('Weapons free'),
  moveUp('Move up'),
  fallBack('Fall back'),
  breach('Breach'),
  cuff('Cuff them'),
  officerDown('Officer down'),
  lockdown('Lock it down');

  const Phrase(this.label);

  final String label;
}

/// One message on the radio: who said which phrase, and anything they added.
class RadioLine {
  const RadioLine(this.who, this.phrase, this.time, [this.detail = '']);

  /// 'You', a squad mate's surname, 'Officer' or 'Dispatch'.
  final String who;
  final Phrase phrase;

  /// Scene time it was said.
  final double time;

  /// Anything after the phrase: "Copy", a report, a reason.
  final String detail;

  bool get mine => who == 'You';

  String get text => detail.isEmpty ? '$who: ${phrase.label}.' : '$who: ${phrase.label}. $detail';
}

/// Radio tuning.
abstract final class Radio {
  /// Messages kept in the log.
  static const int keep = 24;

  /// The medic's extra bandage ("Officer down"), and the solo scenes' one-off favours.
  static const int medicBandages = 1;

  /// Bank: seconds the units outside add to the vault timer ("Need backup").
  static const double vaultDelay = 30;

  /// Bank: seconds before the alarm goes off once you are seen ("Lock it down").
  static const double alarmDelay = 3;

  /// Chase: the truck's top speed while boxed in, and for how long ("Need backup").
  static const double boxPace = 0.85, boxTime = 10;

  /// Chase: seconds until the spike strip ("Lock it down").
  static const double spikeTime = 6;

  /// Subway: seconds the next train is held ("Need backup") and the exits are shut
  /// ("Lock it down").
  static const double trainHold = 20, exitLock = 20;

  /// Standoff: seconds the officers aim faster, focus your target, or stay down.
  static const double standoffOrder = 6;

  /// Raid: how far ahead the squad pushes ("Move up").
  static const double moveUp = 150;

  /// Raid: how close to you a surrendered suspect must be for "Cuff them".
  static const double cuffRange = 300;
}

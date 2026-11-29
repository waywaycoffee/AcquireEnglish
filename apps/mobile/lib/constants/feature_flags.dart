/// Local recording + Tencent cloud pronunciation scoring (「获取评分」).
/// When false, mic/waveform stay; score button and settings card stay hidden.
const bool pronunciationScoringEnabled = true;

/// PRD M4–M5: six-dimension level radar / CEFR numbers.
/// Keep false until gray-release window ends (internal选材 only).
const bool learnerLevelVizEnabled = false;

/// Digital-human oral sessions: prefer press-and-hold simplex (半双工).
/// When false, never auto-join LiveKit open-mic full-duplex for 数字人会话;
/// guided lessons also stay simplex. Peer oral / developer LiveKit stays optional.
const bool digitalHumanFullDuplexEnabled = false;

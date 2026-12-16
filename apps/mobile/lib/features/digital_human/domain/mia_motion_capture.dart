// Motion reference: CMU Graphics Lab Motion Capture Database,
// https://mocap.cs.cmu.edu/ (NSF EIA-0196217).
//
// Sparse controls fitted to the portrait, not actor bone orientations.
// Each take was measured relative to the thorax with a 535/465 arm,
// averaged around the indicated frames and scaled to the clear space
// around Mia's face. Positive X is outwards on either side. Channels:
// wrist X and Y, elbow lateral and forward offsets, palm angle in mrad.
// Finger flexion and palm roll remain part of the semantic hand pose.
typedef _Key = (int, int, int, int, int);

typedef MiaStrokePose = ({
  double x,
  double y,
  double out,
  double reach,
  double angle,
});

/// Playback is phase-based so a pause, interruption or slow display never
/// advances the gesture past the teacher's actual speech cue.
enum MiaStroke {
  wave(_wave),
  offer(_offer),
  respond(_respond),
  explain(_explain),
  point(_point),
  sip(_sip),
  think(_think),
  steer(_steer),
  follow(_follow);

  const MiaStroke(this._keys);
  final List<_Key> _keys;

  MiaStrokePose sample(double phase) {
    // The body rig supplies the approach from rest and the final release.
    // Keep the changes of direction inside the high-weight part of the cue.
    final double t = ((phase - .13) / .66).clamp(0.0, 1.0) * (_keys.length - 1);
    final int i = t.floor().clamp(0, _keys.length - 2);
    final double u = t - i;
    final _Key a = _keys[i > 0 ? i - 1 : i];
    final _Key b = _keys[i];
    final _Key c = _keys[i + 1];
    final _Key d = _keys[i + 2 < _keys.length ? i + 2 : i + 1];

    // Monotone Hermite interpolation. Ease through each reversal without
    // overshooting a finger's clearance or stopping at every sample.
    double slope(int p, int q) => p * q <= 0 ? 0 : 2 * p * q / (p + q);
    final double progress = u * u * (3 - 2 * u);
    final double start = u * (1 - u) * (1 - u);
    final double end = u * u * (1 - u);
    double channel(int prev, int x, int y, int next) =>
        x +
        (y - x) * progress +
        start * slope(x - prev, y - x) -
        end * slope(y - x, next - y);

    return (
      x: channel(a.$1, b.$1, c.$1, d.$1),
      y: channel(a.$2, b.$2, c.$2, d.$2),
      out: channel(a.$3, b.$3, c.$3, d.$3),
      reach: channel(a.$4, b.$4, c.$4, d.$4),
      angle: channel(a.$5, b.$5, c.$5, d.$5) * .001,
    );
  }

  // CMU 141_16, frames 94–160, stride 6.
  static const List<_Key> _wave = <_Key>[
    (438, 680, 109, 194, -229),
    (453, 671, 111, 192, -311),
    (485, 650, 100, 203, 280),
    (466, 662, 98, 201, 360),
    (435, 689, 112, 185, -305),
    (464, 672, 113, 183, -297),
    (501, 649, 105, 196, 246),
    (498, 654, 96, 203, 344),
    (434, 685, 104, 194, -97),
    (430, 690, 112, 187, -360),
    (478, 664, 104, 195, -26),
    (474, 665, 95, 202, 347),
  ];
  // CMU 141_21, frames 72–132, stride 6.
  // Both palms turn up by extending pitch past pi/2, so the forearm
  // rolls naturally from rest without winding the wrist a full turn.
  static const List<_Key> _offer = <_Key>[
    (319, 1000, 39, 66, -1821),
    (329, 981, 45, 69, -1805),
    (342, 954, 48, 73, -1783),
    (360, 924, 51, 79, -1752),
    (379, 898, 54, 85, -1718),
    (394, 878, 56, 89, -1693),
    (402, 871, 57, 92, -1678),
    (406, 875, 56, 93, -1672),
    (401, 893, 54, 92, -1680),
    (389, 936, 50, 88, -1702),
    (368, 990, 39, 81, -1737),
  ];
  // CMU 141_21, frames 72–132, stride 6.
  static const List<_Key> _respond = <_Key>[
    (300, 1005, 37, 60, -1854),
    (315, 998, 41, 64, -1828),
    (338, 979, 44, 72, -1790),
    (362, 955, 48, 79, -1747),
    (381, 933, 52, 85, -1714),
    (392, 920, 55, 89, -1696),
    (396, 914, 56, 90, -1689),
    (396, 915, 56, 90, -1690),
    (388, 922, 52, 88, -1703),
    (369, 945, 46, 82, -1735),
    (322, 996, 36, 67, -1817),
  ];
  // CMU 18_08, frames 1460–1590, stride 10.
  static const List<_Key> _explain = <_Key>[
    (246, 968, 22, 64, -1439),
    (238, 942, 22, 71, -1464),
    (239, 925, 24, 80, -1459),
    (259, 905, 27, 83, -1397),
    (294, 884, 33, 86, -1286),
    (334, 871, 44, 84, -1159),
    (369, 873, 53, 84, -1051),
    (382, 887, 56, 81, -1010),
    (381, 892, 56, 75, -1013),
    (379, 892, 55, 73, -1020),
    (373, 895, 53, 71, -1035),
    (363, 903, 50, 67, -1069),
    (347, 929, 46, 60, -1118),
    (328, 971, 40, 56, -1178),
  ];
  // CMU 13_27, frames 2130–2270, stride 10.
  static const List<_Key> _point = <_Key>[
    (354, 1006, 23, 104, 684),
    (387, 953, 36, 110, 825),
    (415, 883, 33, 134, 944),
    (402, 828, 28, 154, 892),
    (380, 803, 35, 137, 798),
    (372, 800, 34, 133, 763),
    (375, 795, 27, 152, 777),
    (372, 797, 24, 159, 763),
    (367, 808, 32, 141, 743),
    (364, 802, 31, 146, 729),
    (374, 791, 24, 158, 773),
    (379, 791, 27, 154, 791),
    (374, 808, 37, 133, 773),
    (365, 864, 40, 122, 734),
    (356, 948, 30, 119, 694),
  ];
  // CMU 79_38, frames 145–425, stride 28.
  static const List<_Key> _sip = <_Key>[
    (212, 850, 6, 167, -733),
    (164, 745, 3, 201, -740),
    (155, 718, 2, 210, -742),
    (150, 698, 0, 216, -742),
    (145, 676, 0, 222, -745),
    (139, 646, -2, 228, -732),
    (140, 622, -1, 228, -692),
    (139, 620, 0, 228, -676),
    (138, 621, 0, 227, -691),
    (188, 704, 4, 208, -742),
    (270, 802, 11, 178, -736),
  ];
  // CMU 13_04, frames 1490–1730, stride 20.
  static const List<_Key> _think = <_Key>[
    (285, 1013, 18, 82, -385),
    (306, 946, 19, 105, -336),
    (262, 830, 10, 144, -391),
    (197, 748, -4, 168, -491),
    (169, 725, -11, 174, -539),
    (157, 727, -12, 175, -562),
    (149, 732, -13, 175, -576),
    (145, 742, -14, 175, -583),
    (143, 753, -13, 174, -591),
    (140, 753, -16, 176, -596),
    (139, 755, -17, 176, -596),
    (138, 759, -18, 176, -599),
    (138, 761, -20, 177, -601),
  ];
  // CMU 79_76, frames 575–707, stride 12.
  // The two grips follow opposite ends of a wheel of radius 288.
  // Common vertical motion is retained from the midpoint of both wrists.
  static const List<_Key> _steer = <_Key>[
    (288, 913, -2, 94, -245),
    (286, 881, 1, 96, -410),
    (283, 865, 3, 97, -474),
    (288, 888, 3, 96, -311),
    (287, 906, 1, 95, -212),
    (285, 930, 1, 92, -143),
    (284, 942, 1, 89, -123),
    (287, 914, 2, 93, -208),
    (288, 888, 4, 95, -277),
    (288, 875, 5, 97, -329),
    (287, 862, 5, 98, -374),
    (287, 876, 5, 95, -356),
  ];
  // CMU 79_76, frames 575–707, stride 12.
  static const List<_Key> _follow = <_Key>[
    (288, 893, 4, 93, -315),
    (286, 956, 8, 80, -150),
    (283, 977, 7, 78, -86),
    (288, 906, 4, 91, -249),
    (287, 867, 1, 100, -348),
    (285, 851, 1, 102, -417),
    (284, 851, 0, 101, -437),
    (287, 872, -1, 99, -352),
    (288, 886, -2, 97, -283),
    (288, 903, -5, 95, -231),
    (287, 916, -7, 92, -186),
    (287, 920, -7, 90, -204),
  ];
}

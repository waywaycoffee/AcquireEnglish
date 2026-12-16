import 'dart:io';
import 'dart:isolate';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

typedef Entry = Map<String, Object?>;

Future<String?> referenceFile() async {
  if (!Platform.isAndroid) return null;
  final dir = await getExternalStorageDirectory();
  if (dir == null) return null;
  final file = File('${dir.path}/study-reference.sqlite');
  return await file.exists() ? file.path : null;
}

/// Only the local study export is accepted. Never send these rows to the API.
List<Entry> readReference(
  String path,
  String section,
  String value,
  int offset,
) {
  final db = sqlite3.open(path, mode: OpenMode.readOnly);
  try {
    db.execute('PRAGMA trusted_schema=OFF');
    if (db.userVersion != 2) throw const FormatException('Wrong study export');
    List<Entry> rows(String sql, [List<Object?> args = const []]) =>
        db.select(sql, args).map((r) => Map<String, Object?>.from(r)).toList();
    switch (section) {
      case 'particles':
        return rows(
          'SELECT id,id AS word,prototype AS chinese FROM particles ORDER BY id',
        );
      case 'particle':
        return rows(
          'SELECT c.*,p.title AS angle,n.title AS groupName FROM perspectives p JOIN nodes n ON n.perspective=p.id JOIN links l ON l.node=n.id JOIN cards c ON c.id=l.card_id WHERE p.particle=? ORDER BY p.id,n.id,c.word LIMIT 41 OFFSET ?',
          [value, offset],
        );
      case 'practice':
        if (db
            .select(
              "SELECT 1 FROM sqlite_master WHERE type='table' AND name='practice'",
            )
            .isEmpty)
          return [];
        return rows(
          'SELECT prompt,answers,hint FROM practice WHERE card_id=?',
          [value],
        );
      case 'details':
        return [
          ...rows(
            "SELECT 'tag' AS type,scene,pattern,cn_trap,register FROM tags WHERE card_id=?",
            [value],
          ),
          ...rows(
            "SELECT 'example' AS type,english,chinese,topic,method FROM examples WHERE card_id=? ORDER BY position",
            [value],
          ),
          ...rows(
            "SELECT 'link' AS type,c.*,r.note FROM relations r JOIN cards c ON r.target_id=c.id WHERE r.source_id=? ORDER BY r.rank",
            [value],
          ),
        ];
      case 'cards':
        if (value.isEmpty)
          return rows(
            'SELECT * FROM cards ORDER BY search,id LIMIT 41 OFFSET ?',
            [offset],
          );
        return rows(
          'SELECT * FROM cards WHERE instr(search,?)>0 OR instr(lower(word),?)>0 OR instr(chinese,?)>0 OR substr(id,5,12)=? ORDER BY search=? DESC, search,id LIMIT 41 OFFSET ?',
          [value, value, value, value, value, offset],
        );
      default:
        throw ArgumentError('Invalid section');
    }
  } finally {
    db.close();
  }
}

Future<List<Entry>> queryReference(
  String path,
  String section,
  String value,
  int offset,
) => Isolate.run(() => readReference(path, section, value, offset));

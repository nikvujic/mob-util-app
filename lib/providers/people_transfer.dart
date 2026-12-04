import 'dart:convert';

import 'package:the_app/models/people.dart';

/// People as text, to copy and paste (People's menu: Export, Import):
/// the people picked, the relations between them, and how they stand on
/// the board to each other. Imported, they're new people (their own
/// ids), placed together beside those already there.

/// What the text says it is, and its shape's version.
const peopleFormat = 'the-app/people';
const peopleFormatVersion = 1;

/// [people] as JSON text to import elsewhere: each with a number of its
/// own in the text (not its id here), the relations [book] has between
/// them, and their places from the top left of them all.
String exportPeople(List<Person> people, PeopleBook book) {
  final refs = {
    for (var i = 0; i < people.length; i++) people[i].id: '${i + 1}',
  };
  final left = people.isEmpty
      ? 0.0
      : people.map((p) => p.x).reduce((a, b) => a < b ? a : b);
  final top = people.isEmpty
      ? 0.0
      : people.map((p) => p.y).reduce((a, b) => a < b ? a : b);
  return const JsonEncoder.withIndent('  ').convert({
    'format': peopleFormat,
    'version': peopleFormatVersion,
    'people': [
      for (final p in people)
        {
          'ref': refs[p.id],
          'name': p.name,
          'gender': p.gender.name,
          if (p.birthday != null) 'birthday': p.birthday!.toJson(),
          if (p.deceased) 'deceased': true,
          if (p.diedOn != null) 'diedOn': p.diedOn!.toJson(),
          if (p.highlighted) 'highlighted': true,
          if (p.note.isNotEmpty) 'note': p.note,
          if (!p.inDates) 'inDates': false,
          'x': p.x - left,
          'y': p.y - top,
        },
    ],
    'relations': [
      for (final r in book.relations)
        if (refs[r.from] case final from?)
          if (refs[r.to] case final to?)
            {
              'kind': r.kind.name,
              'from': from,
              'to': to,
              if (r.former) 'former': true,
              if (r.label.isNotEmpty) 'label': r.label,
            },
    ],
  });
}

/// A relation read from pasted text, between two [PersonImport.ref]s.
typedef RelationImport = ({
  RelationKind kind,
  String from,
  String to,
  bool former,
  String label,
});

/// A person read from pasted text, not yet added: [person]'s id is its
/// [ref] in the text, its place from the top left of those pasted.
/// [relations] are all the text's (each import keeps those between the
/// people picked).
class PersonImport {
  final String ref;
  final Person person;
  final List<RelationImport> relations;

  const PersonImport(this.ref, this.person, this.relations);
}

/// Reads the people in pasted [text], as exported (even with words or a
/// code fence around it). Ones with no name are left out, with their
/// relations. Throws a [FormatException] saying what's wrong.
List<PersonImport> parsePeople(String text) {
  final start = text.indexOf('{');
  final end = text.lastIndexOf('}');
  if (start < 0 || end < start) {
    throw const FormatException('No people in the pasted text.');
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(text.substring(start, end + 1));
  } on FormatException {
    throw const FormatException("The pasted text isn't readable people.");
  }
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('No people in the pasted text.');
  }
  final format = decoded['format'];
  if (format != null && format != peopleFormat) {
    throw const FormatException("The pasted text isn't people.");
  }
  final version = decoded['version'];
  if (version is int && version > peopleFormatVersion) {
    throw const FormatException(
        'These people are from a newer version of the app. Update it first.');
  }
  final list = decoded['people'];
  if (list is! List) {
    throw const FormatException('No people in the pasted text.');
  }
  final people = <(String, Person)>[];
  for (var i = 0; i < list.length; i++) {
    final json = list[i];
    if (json is! Map<String, dynamic>) continue;
    final read = _readPerson(json, '${json['ref'] ?? 'n$i'}');
    if (read != null) people.add(read);
  }
  if (people.isEmpty) {
    throw const FormatException('No people with a name in the pasted text.');
  }
  final refs = {for (final (ref, _) in people) ref};
  final relations = <RelationImport>[];
  if (decoded['relations'] case final List rels) {
    for (final r in rels) {
      if (r is! Map<String, dynamic>) continue;
      final kind = RelationKind.fromId(r['kind'] as String?);
      final from = '${r['from']}', to = '${r['to']}';
      if (kind == null || !refs.contains(from) || !refs.contains(to)) {
        continue;
      }
      if (from == to) continue;
      relations.add((
        kind: kind,
        from: from,
        to: to,
        former: r['former'] == true,
        label: r['label'] is String ? r['label'] as String : '',
      ));
    }
  }
  return [
    for (final (ref, person) in people) PersonImport(ref, person, relations),
  ];
}

(String, Person)? _readPerson(Map<String, dynamic> json, String ref) {
  final name = json['name'];
  if (name is! String || name.trim().isEmpty) return null;
  PersonDate? date(Object? d) {
    if (d is! Map<String, dynamic>) return null;
    try {
      final read = PersonDate.fromJson(d);
      if (read.month < 1 || read.month > 12) return null;
      if (read.day < 1 || read.day > 31) return null;
      return read;
    } on Object {
      return null;
    }
  }

  double place(Object? v) => v is num && v.isFinite ? v.toDouble() : 0;
  return (
    ref,
    Person(
      id: ref,
      name: name.trim(),
      gender: Gender.fromId(json['gender'] as String?),
      birthday: date(json['birthday']),
      deceased: json['deceased'] == true,
      diedOn: date(json['diedOn']),
      highlighted: json['highlighted'] == true,
      note: json['note'] is String ? json['note'] as String : '',
      inDates: json['inDates'] != false,
      x: place(json['x']),
      y: place(json['y']),
    ),
  );
}

/// Plain data classes over the SQLite rows.
library;

class Course {
  final int id;
  final String name;
  final String code;
  final String term;
  final String description;
  Course(this.id, this.name, this.code, this.term, this.description);
  factory Course.from(Map<String, Object?> m) => Course(
        m['id'] as int,
        (m['name'] ?? '') as String,
        (m['code'] ?? '') as String,
        (m['term'] ?? '') as String,
        (m['description'] ?? '') as String,
      );
}

class Module {
  final int id;
  final int courseId;
  final String title;
  final int position;
  Module(this.id, this.courseId, this.title, this.position);
  factory Module.from(Map<String, Object?> m) => Module(
        m['id'] as int,
        (m['course_id'] as int?) ?? 0,
        (m['title'] ?? '') as String,
        (m['position'] as int?) ?? 0,
      );
}

class TblMaterial {
  final int id;
  final int moduleId;
  final String title;
  final String kind; // note | link
  final String body;
  final String link;
  TblMaterial(this.id, this.moduleId, this.title, this.kind, this.body, this.link);
  factory TblMaterial.from(Map<String, Object?> m) => TblMaterial(
        m['id'] as int,
        (m['module_id'] as int?) ?? 0,
        (m['title'] ?? '') as String,
        (m['kind'] ?? 'note') as String,
        (m['body'] ?? '') as String,
        (m['link'] ?? '') as String,
      );
}

class Student {
  final int id;
  final String name;
  final String number;
  final String gender; // M | F
  final String email;
  final bool active;
  Student(this.id, this.name, this.number, this.gender, this.email, this.active);
  factory Student.from(Map<String, Object?> m) => Student(
        m['id'] as int,
        (m['name'] ?? '') as String,
        (m['student_no'] ?? '') as String,
        (m['gender'] ?? 'M') as String,
        (m['email'] ?? '') as String,
        ((m['active'] as int?) ?? 1) == 1,
      );
  String get initials => name.trim().isEmpty ? '?' : name.trim().split(RegExp(r'\s+')).take(2).map((w) => w[0].toUpperCase()).join();
}

class TblSession {
  final int id;
  final int courseId;
  final String title;
  final String date;
  final String status; // planned | live | done
  final String code;
  final int currentStep;
  /// The module this session belongs to. Null only on rows created before
  /// modules owned sessions.
  final int? moduleId;
  TblSession(this.id, this.courseId, this.title, this.date, this.status, this.code, this.currentStep, [this.moduleId]);
  factory TblSession.from(Map<String, Object?> m) => TblSession(
        m['id'] as int,
        (m['course_id'] as int?) ?? 0,
        (m['title'] ?? '') as String,
        (m['session_date'] ?? '') as String,
        (m['status'] ?? 'planned') as String,
        (m['attendance_code'] ?? '') as String,
        (m['current_step'] as int?) ?? 0,
        m['module_id'] as int?,
      );
}

class SessionStep {
  final int id;
  final int sessionId;
  final String kind; // irat | trat | clarify | application | peer | wrap
  final String title;
  final int position;
  final int durationMin;
  final String? startedAt;
  final String? endedAt;
  /// When set, students cannot enter this step without typing this key.
  final String? gatePassword;
  SessionStep(this.id, this.sessionId, this.kind, this.title, this.position, this.durationMin, this.startedAt, this.endedAt,
      {this.gatePassword});
  factory SessionStep.from(Map<String, Object?> m) => SessionStep(
        m['id'] as int,
        (m['session_id'] as int?) ?? 0,
        (m['kind'] ?? '') as String,
        (m['title'] ?? '') as String,
        (m['position'] as int?) ?? 0,
        (m['duration_min'] as int?) ?? 0,
        m['started_at'] as String?,
        m['ended_at'] as String?,
        gatePassword: m['gate_password'] as String?,
      );
  bool get isQuiz => kind == 'irat' || kind == 'trat';
  bool get locked => (gatePassword ?? '').isNotEmpty;
}

class Team {
  final int id;
  final int sessionId;
  final String name;
  final String color;
  Team(this.id, this.sessionId, this.name, this.color);
  factory Team.from(Map<String, Object?> m) => Team(
        m['id'] as int,
        (m['session_id'] as int?) ?? 0,
        (m['name'] ?? '') as String,
        (m['color'] ?? '#4F46E5') as String,
      );
}

class Question {
  final int id;
  final int? moduleId;
  final int? parentId;
  final String type; // mcq | tf | essay | case
  final String stem;
  final String explanation;
  final String difficulty;
  final double points;
  final String image;
  final String answer;
  final double tolerance;

  /// The teacher marked this question to look at again. Separate from the
  /// automatic item-analysis warning, which is computed from the answers.
  final bool reviewFlag;
  Question(this.id, this.moduleId, this.parentId, this.type, this.stem, this.explanation, this.difficulty, this.points,
      {this.image = '', this.answer = '', this.tolerance = 0, this.reviewFlag = false});
  factory Question.from(Map<String, Object?> m) => Question(
        m['id'] as int,
        m['module_id'] as int?,
        m['parent_id'] as int?,
        (m['type'] ?? 'mcq') as String,
        (m['stem'] ?? '') as String,
        (m['explanation'] ?? '') as String,
        (m['difficulty'] ?? 'medium') as String,
        ((m['points'] as num?) ?? 1).toDouble(),
        image: (m['image'] ?? '') as String,
        answer: (m['answer'] ?? '') as String,
        tolerance: ((m['tolerance'] as num?) ?? 0).toDouble(),
        reviewFlag: ((m['review_flag'] as num?) ?? 0) != 0,
      );
}

class Option {
  final int id;
  final int questionId;
  final String label;
  final String text;
  final String pair;
  final bool correct;
  Option(this.id, this.questionId, this.label, this.text, this.correct, {this.pair = ''});
  factory Option.from(Map<String, Object?> m) => Option(
        m['id'] as int,
        (m['question_id'] as int?) ?? 0,
        (m['label'] ?? '') as String,
        (m['text'] ?? '') as String,
        ((m['is_correct'] as int?) ?? 0) == 1,
        pair: (m['pair'] ?? '') as String,
      );
}

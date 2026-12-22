import 'backend.dart';

/// A ready-to-run demo course (CMS 241) so every screen has real content the
/// first time the app opens.
Future<void> seedSchedule(Backend b) async {
  final courses = await b.rawQuery('SELECT id FROM courses ORDER BY id LIMIT 1');
  final courseId = courses.isEmpty ? null : courses.first['id'] as int?;
  final lectures = <List<String>>[
    ['Saturday', '09:00', '10:30', 'Cardiac output & blood pressure', 'Lecture hall 3', 'Mansoura University · Faculty of Medicine'],
    ['Sunday', '11:00', '12:30', 'Respiratory physiology', 'Lecture hall 1', 'Mansoura University · Faculty of Medicine'],
    ['Tuesday', '09:00', '10:30', 'Cardiovascular pharmacology', 'Lecture hall 3', 'Mansoura University · Faculty of Medicine'],
    ['Thursday', '13:00', '14:30', 'TBL session — readiness and application', 'Small group room B', 'Mansoura University · Faculty of Medicine'],
  ];
  for (final l in lectures) {
    await b.insert('schedule_items', {
      'course_id': courseId,
      'day': l[0],
      'start_time': l[1],
      'end_time': l[2],
      'topic': l[3],
      'place': l[4],
      'university': l[5],
    });
  }
}

Future<void> seedDatabase(Backend b) async {
  final now = DateTime.now().toIso8601String();

  final courseId = await b.insert('courses', {
    'name': 'Cardiovascular & Respiratory',
    'code': 'CMS 241',
    'term': 'Year 2 · Fall 2026',
    'description': 'Integrated module: cardiac physiology, respiratory physiology and cardiovascular pharmacology.',
    'created_at': now,
  });

  final modules = <String, int>{};
  final moduleTitles = [
    'Cardiac output & blood pressure',
    'Respiratory physiology',
    'Cardiovascular pharmacology',
  ];
  for (var i = 0; i < moduleTitles.length; i++) {
    modules[moduleTitles[i]] = await b.insert('modules', {
      'course_id': courseId,
      'title': moduleTitles[i],
      'position': i,
    });
  }

  final materials = <List<String>>[
    ['Cardiac output — reading', 'note', 'Cardiac output = heart rate × stroke volume. Stroke volume depends on preload, afterload and contractility. Mean arterial pressure ≈ diastolic pressure + one third of the pulse pressure.', ''],
    ['Frank–Starling curve', 'note', 'As end-diastolic volume rises, stroke volume rises until the muscle is over-stretched. This is the basis of the preload–output relationship.', ''],
    ['ECG basics (video)', 'link', '', 'https://www.youtube.com/results?search_query=ecg+basics+lecture'],
    ['Lung volumes & capacities', 'note', 'Tidal volume, inspiratory reserve volume, expiratory reserve volume and residual volume combine into the four capacities.', ''],
    ['Spirometry interpretation guide', 'link', '', 'https://www.ncbi.nlm.nih.gov/books/NBK554504/'],
    ['Antihypertensive drug classes', 'note', 'ACE inhibitors, ARBs, calcium channel blockers, thiazides and beta blockers. Know the first-line choice and the main side effect of each class.', ''],
  ];
  final order = [0, 0, 0, 1, 1, 2];
  for (var i = 0; i < materials.length; i++) {
    await b.insert('materials', {
      'module_id': modules[moduleTitles[order[i]]],
      'title': materials[i][0],
      'kind': materials[i][1],
      'body': materials[i][2],
      'link': materials[i][3],
      'created_at': now,
    });
  }

  final students = <List<String>>[
    ['Ahmed Samir', 'CMS241-01', 'M'],
    ['Mona Khaled', 'CMS241-02', 'F'],
    ['Youssef Adel', 'CMS241-03', 'M'],
    ['Salma Hosny', 'CMS241-04', 'F'],
    ['Omar Ibrahim', 'CMS241-05', 'M'],
    ['Nourhan Ali', 'CMS241-06', 'F'],
    ['Karim Fathy', 'CMS241-07', 'M'],
    ['Aya Mostafa', 'CMS241-08', 'F'],
    ['Hassan Mahmoud', 'CMS241-09', 'M'],
    ['Mariam Tarek', 'CMS241-10', 'F'],
    ['Tamer Nabil', 'CMS241-11', 'M'],
    ['Dina Sameh', 'CMS241-12', 'F'],
    ['Mostafa Gamal', 'CMS241-13', 'M'],
    ['Rana Wael', 'CMS241-14', 'F'],
    ['Ziad Hany', 'CMS241-15', 'M'],
    ['Hana Emad', 'CMS241-16', 'F'],
  ];
  final ids = <int>[];
  for (final s in students) {
    final id = await b.insert('students', {
      'name': s[0],
      'student_no': s[1],
      'gender': s[2],
      'email': '',
      'active': 1,
      'created_at': now,
    });
    ids.add(id);
    await b.insert('enrollments', {'course_id': courseId, 'student_id': id});
  }

  final lectures = <List<String>>[
    ['Saturday', '09:00', '10:30', 'Cardiac output & blood pressure', 'Lecture hall 3', 'Mansoura University · Faculty of Medicine'],
    ['Sunday', '11:00', '12:30', 'Respiratory physiology', 'Lecture hall 1', 'Mansoura University · Faculty of Medicine'],
    ['Tuesday', '09:00', '10:30', 'Cardiovascular pharmacology', 'Lecture hall 3', 'Mansoura University · Faculty of Medicine'],
    ['Thursday', '13:00', '14:30', 'TBL session — readiness and application', 'Small group room B', 'Mansoura University · Faculty of Medicine'],
  ];
  for (final l in lectures) {
    await b.insert('schedule_items', {
      'course_id': courseId,
      'day': l[0],
      'start_time': l[1],
      'end_time': l[2],
      'topic': l[3],
      'place': l[4],
      'university': l[5],
    });
  }

  final today = DateTime.now().toIso8601String().substring(0, 10);
  final sessionId = await b.insert('sessions', {
    'course_id': courseId,
    'module_id': modules[moduleTitles[0]],
    'title': 'Session 1 — Cardiac output & blood pressure',
    'session_date': today,
    'status': 'planned',
    'attendance_code': 'CMS241',
    'current_step': 0,
    'created_at': now,
  });
  final steps = <List<Object>>[
    ['irat', 'iRAT — individual readiness', 10],
    ['trat', 'tRAT — team readiness', 20],
    ['clarify', 'Clarification', 10],
    ['application', 'Application exercise', 25],
    ['peer', 'Peer evaluation', 5],
    ['wrap', 'Wrap-up & report', 5],
  ];
  for (var i = 0; i < steps.length; i++) {
    await b.insert('session_steps', {
      'session_id': sessionId,
      'kind': steps[i][0],
      'title': steps[i][1],
      'position': i,
      'duration_min': steps[i][2],
    });
  }

  final qs = <List<Object>>[
    [
      'mcq',
      'Which factor most directly determines systolic blood pressure?',
      'Systolic pressure reflects the ejected stroke volume against arterial compliance.',
      [
        ['A', 'Stroke volume and arterial compliance', 1],
        ['B', 'Heart rate alone', 0],
        ['C', 'Venous return only', 0],
        ['D', 'Respiratory rate', 0],
        ['E', 'Blood viscosity alone', 0],
      ],
    ],
    [
      'mcq',
      'A patient with a failing left ventricle has an ejection fraction of 30%. Which statement is most accurate?',
      'A reduced ejection fraction means the ventricle empties less completely, so stroke volume falls.',
      [
        ['A', 'Stroke volume is reduced because less blood is ejected per beat', 1],
        ['B', 'Stroke volume is normal because heart rate rises', 0],
        ['C', 'End-diastolic volume is always low', 0],
        ['D', 'Cardiac output cannot fall while heart rate is high', 0],
      ],
    ],
    ['tf', 'Cardiac output equals heart rate multiplied by stroke volume.', 'This is the definition of cardiac output.', [['T', 'True', 1], ['F', 'False', 0]]],
    ['tf', 'During dynamic exercise, systemic vascular resistance rises sharply.', 'It falls, because arterioles in working muscle dilate.', [['T', 'True', 0], ['F', 'False', 1]]],
    [
      'mcq',
      'According to the Frank–Starling relationship, an increase in preload normally causes:',
      'More stretch means a stronger contraction up to a physiological limit.',
      [
        ['A', 'A larger stroke volume', 1],
        ['B', 'A smaller stroke volume', 0],
        ['C', 'No change in stroke volume', 0],
        ['D', 'A fall in heart rate only', 0],
      ],
    ],
    [
      'mcq',
      'A sudden drop in arterial pressure is corrected within seconds mainly by:',
      'The baroreceptor reflex increases sympathetic outflow and heart rate.',
      [
        ['A', 'The baroreceptor reflex', 1],
        ['B', 'The renin–angiotensin system', 0],
        ['C', 'Erythropoietin release', 0],
        ['D', 'ADH secretion alone', 0],
      ],
    ],
    [
      'mcq',
      'An ACE inhibitor lowers blood pressure mainly by:',
      'Less angiotensin II means vasodilatation and reduced aldosterone.',
      [
        ['A', 'Reducing angiotensin II formation', 1],
        ['B', 'Blocking beta-1 receptors', 0],
        ['C', 'Increasing sodium reabsorption', 0],
        ['D', 'Directly relaxing venous smooth muscle only', 0],
      ],
    ],
    [
      'essay',
      'Explain how the body restores blood pressure within one minute after standing up quickly.',
      'Baroreceptors in the carotid sinus and aortic arch sense the fall in stretch, sympathetic outflow rises, heart rate and vascular resistance increase, and venous return improves.',
      [],
    ],
  ];
  for (var i = 0; i < qs.length; i++) {
    final q = qs[i];
    final qid = await b.insert('questions', {
      'course_id': courseId,
      'module_id': modules[moduleTitles[i < 2 ? 0 : (i < 4 ? 0 : (i < 7 ? 2 : 0))]],
      'type': q[0],
      'stem': q[1],
      'explanation': q[2],
      'difficulty': i % 3 == 0 ? 'easy' : (i % 3 == 1 ? 'medium' : 'hard'),
      'points': 1,
      'created_at': now,
    });
    final opts = q[3] as List<List<Object>>;
    for (var j = 0; j < opts.length; j++) {
      await b.insert('question_options', {
        'question_id': qid,
        'label': opts[j][0],
        'text': opts[j][1],
        'is_correct': opts[j][2],
        'position': j,
      });
    }
    await b.insert('session_questions', {'session_id': sessionId, 'question_id': qid, 'position': i, 'phase': 'irat'});
  }
}

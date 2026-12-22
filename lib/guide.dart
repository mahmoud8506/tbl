import 'dart:typed_data';

import 'pdf.dart';

/// One block of the in-app guide.
class GuideSection {
  final String title;
  final List<String> lines;
  const GuideSection(this.title, this.lines);
}

class GuideVideo {
  final String title;
  final String url;
  final String note;
  const GuideVideo(this.title, this.url, this.note);
}

/// The videos embedded in the ECU team-based learning module, checked one by
/// one: each still loads and is about TBL.
const guideVideos = <GuideVideo>[
  GuideVideo('Team Based Learning', 'https://www.youtube.com/watch?v=KcZs3aQ8-64',
      'A short introduction to what TBL is and why the class is run this way.'),
  GuideVideo('IF-AT Features', 'https://www.youtube.com/watch?v=z70_H-DBBq0',
      'How the scratch-off answer cards give a team instant feedback and a second try.'),
  GuideVideo('clip04 (team formation, TBL channel)', 'https://www.youtube.com/watch?v=sRNpaA8pU_0',
      'How to form teams the TBL way: teacher-formed, mixed, and fixed.'),
];

const guideSections = <GuideSection>[
  GuideSection('What team-based learning is', [
    'Students prepare before class, then use the class time on readiness tests and on applying the material in teams.',
    'The cycle repeats for every module: prepare, readiness assurance, application.',
    'Four principles: teams are formed by the teacher, every student is accountable on their own, class work is team work, and feedback comes often and quickly.',
  ]),
  GuideSection('Set up the course', [
    '1. Courses & materials: create the course (code, term).',
    '2. Under the course, add its modules. Each module holds the material and its own sessions.',
    '3. Under a module, add sessions. A module shows how many sessions it has, their dates and their state (not started, in progress, finished). A module\'s marks are the sum of its sessions\' marks.',
    '4. Material can be added to the module, and separately to a session. A session\'s material is only for that session.',
    '5. Students: add them one by one, paste a class list, or import an Excel file (name, number, M or F). The same import can be run from a session to add and check students in at once.',
  ]),
  GuideSection('Form the teams', [
    'Teams belong to one session. You can draw them any day, before the session or on the day.',
    'Choose who goes into the draw: the students who checked in, or the whole course roster.',
    'Choose how many students per team; the draw is random, males together and females together.',
    'Name each team whatever you like (Team A, or a name of your own). Students see their team and their teammates on every step.',
    'The moment teams are formed the app writes a PDF of every team with its members. Export PDF writes it again later.',
  ]),
  GuideSection('Before the session', [
    'Put the reading, the case or the link on the session (Material for this session).',
    'Tick who came prepared on the session overview (Pre-class preparation).',
    'Answer sheets (PDF): six sheets on an A4 page, each with the student\'s name, ID and team, their own answer bubbles and the team\'s answer bubbles. The rows follow the session\'s questions, and a long session continues on another sheet.',
    'Questions (PPTX): the deck to project. Cover slide with the session name, then every team with its members, then one question per slide, then the answer key at the end.',
  ]),
  GuideSection('Run the session', [
    'Sessions -> Open shows the session overview: who is checked in, teams, questions, total time and the steps in order.',
    'Each step has its own time. Tap the minutes to change it; your number is used. Start step runs the countdown, and when it reaches zero the step closes and the next one opens.',
    'iRAT: every student answers the readiness questions on their own.',
    'tRAT: the same questions, one answer per team. The team sees the answer once it is submitted and who submitted it.',
    'Clarification: go through what the teams missed.',
    'Application: teams work the case, then report.',
    'Peer evaluation: each student rates their teammates.',
    'The eye button next to any step opens it exactly as a student sees it, without saving anything.',
  ]),
  GuideSection('After the session', [
    'Results shows the iRAT and tRAT marks, per student and per team.',
    'Session Excel exports the marks; the questions export gives you a file to keep or print.',
    'The answer sheets and the teams PDF stay in your Downloads folder.',
  ]),
  GuideSection('When there is no internet', [
    'Nothing in the app needs a connection: the course, the students, the questions and the marks all live in one file on the device (tbl.db).',
    'Print the answer sheets before class and hand them out; students fill the bubbles with a pen.',
    'The deck can be projected from the same laptop without a connection.',
  ]),
];

/// The same guide as a printable PDF.
Uint8List buildGuidePdf() {
  final doc = PdfDoc(title: 'TBL - how this course works');
  doc.heading('TBL - how this course works');
  doc.muted('Team-based learning, from setting up a course to the marks at the end.');
  doc.gap(10);
  for (final section in guideSections) {
    doc.subheading(section.title);
    for (final line in section.lines) {
      doc.text(line);
    }
    doc.gap(8);
  }
  doc.subheading('Videos');
  for (final v in guideVideos) {
    doc.text('${v.title} - ${v.url}');
    doc.muted(v.note, indent: 10);
  }
  return doc.build();
}

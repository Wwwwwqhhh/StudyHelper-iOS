// Host-side check of the Android Java projection against the real ArkTS projection.
// Requires JDK 17+ (JAVA_HOME) and an org.json JVM jar (WIDGET_JSON_JAR).
// org.json is already supplied by Android on devices; this jar is only for this host check.
import assert from 'node:assert/strict';
import { mkdtempSync, writeFileSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { execFileSync } from 'node:child_process';
import { DatabaseSync } from 'node:sqlite';
import { api } from './course-agent-test-api.mjs';

assert.ok(process.env.WIDGET_JSON_JAR, 'Set WIDGET_JSON_JAR to an org.json JVM jar');
const jar = resolve(process.env.WIDGET_JSON_JAR);
const root = new URL('../', import.meta.url);
const native = new URL('.arkui-x/android/app/src/main/java/com/hdukk/studyhelper/', root);
const temp = mkdtempSync(join(tmpdir(), 'studyhelper-widget-'));
const tool = name => process.env.JAVA_HOME ? join(process.env.JAVA_HOME, 'bin', name + (process.platform === 'win32' ? '.exe' : '')) : name;
try {
  const runner = join(temp, 'WidgetSnapshotCheck.java');
  writeFileSync(runner, `package com.hdukk.studyhelper;
import org.json.*;
public final class WidgetSnapshotCheck {
  public static void main(String[] args) throws Exception {
    JSONObject input = new JSONObject(new String(java.nio.file.Files.readAllBytes(java.nio.file.Paths.get(args[0])), java.nio.charset.StandardCharsets.UTF_8));
    System.out.println(ScheduleWidgetSnapshot.project(input.getString("start"), input.getString("term"), input.getJSONArray("entries"), input.getJSONArray("periods")));
  }
}`);
  execFileSync(tool('javac'), ['-encoding', 'UTF-8', '-cp', jar, '-d', temp,
    new URL('ScheduleWidgetSnapshot.java', native).pathname.replace(/^\/(\w:)/, '$1'), runner]);
  const entry = (title, weekday, first, last, weeks) => ({ id: title, title, weekday, startSection: first, endSection: last,
    weeks, teacher: '任课教师', location: 'A101', weeksText: '', startTime: '', endTime: '' });
  const periods = [{ section: 1, startTime: '08:00', endTime: '08:45' }];
  const entries = [entry('数据库', 1, 1, 2, [1, 2]), entry('重叠课程', 1, 2, 3, [1]),
    entry('晚课', 7, 13, 14, [2]), entry('周三', 3, 1, 1, [1, 2])];
  for (const start of ['2026-12-07', '2026-12-09', '']) {
    const input = join(temp, 'input.json');
    writeFileSync(input, JSON.stringify({ start, term: start ? '秋季' : '', entries, periods }));
    const actual = JSON.parse(execFileSync(tool('java'), ['-Dfile.encoding=UTF-8', '-cp', temp + (process.platform === 'win32' ? ';' : ':') + jar,
      'com.hdukk.studyhelper.WidgetSnapshotCheck', input], { encoding: 'utf8' }));
    const expected = api.makeScheduleWidgetSnapshot(start, start ? '秋季' : '', entries,
      { name: '作息', fixedDuration: true, duration: 45, periods });
    assert.deepEqual(actual, expected, 'Android/ArkTS snapshot mismatch: ' + start);
  }

  // Execute the actual Java reader's SQL against an existing database, including the clear case.
  const source = readFileSync(new URL('ScheduleWidgetDatabase.java', native), 'utf8');
  const literals = source.match(/String sql = ([\s\S]*?);/)[1].match(/"(?:[^"\\]|\\.)*"/g);
  const sql = literals.map(value => JSON.parse(value)).join('');
  const db = new DatabaseSync(join(temp, 'studyhelper.db'));
  try {
    db.exec(`CREATE TABLE current_schedule(id,start_date,academic_term);
      CREATE TABLE schedule_entries(id,title,teacher,location,weekday,start_section,end_section,weeks);
      CREATE TABLE course_period_times(section,start_time,end_time);
      INSERT INTO current_schedule VALUES(1,'2026-12-07','秋季');
      INSERT INTO schedule_entries VALUES('old','旧课表课程','老师','A101',1,1,2,'[1,2]');
      INSERT INTO course_period_times VALUES(1,'08:00','08:45');`);
    const rows = db.prepare(sql).all();
    assert.deepEqual(rows.map(row => row.kind), ['meta', 'entry', 'period']);
    assert.equal(rows[1].a, '旧课表课程');
    assert.equal(rows[2].b, '08:00');
    db.exec('DELETE FROM current_schedule; DELETE FROM schedule_entries');
    assert.deepEqual(db.prepare(sql).all().map(row => row.kind), ['period']);
  } finally { db.close(); }
  console.log('PASS: 3 Android/ArkTS projection comparisons; existing/cleared database SQL checks');
} finally { rmSync(temp, { recursive: true, force: true }); }

/**
 * ATLAS Scheduler - Core Scheduling Engine
 * Implements all policies from the user specification
 */
/* eslint-disable */
import { SchoolLevel, Term, Day } from "./models";
/** Main Scheduler class that generates weekly schedules following all the specified policies */
export class Scheduler {
    config;
    crudConfig;
    teacherPool;
    classroomPool;
    constructor(config, crudConfig, teachers, classrooms) {
        this.config = config;
        this.crudConfig = crudConfig;
        this.teacherPool = teachers;
        this.classroomPool = classrooms;
    }
    /** Policy 1: Admin-configurable meetings per week (not hardcoded 4x) */
    setWeeklyMeetings(subject, meetingCount) {
        subject.weeklyMeetings = meetingCount;
        return subject;
    }
    /** Policy 2: Maintain consistent period (Mon-Thu) when same pattern */
    assignConsistentPeriods(subject, period) {
        if (subject.weeklyMeetings <= 4 && !subject.isFridayOnly) {
            const days = [Day.MON, Day.TUE, Day.WED, Day.THU];
            for (let i = 0; i < subject.weeklyMeetings; i++) {
                const day = days[i];
                if (!subject.periodAssignments)
                    subject.periodAssignments = {};
                subject.periodAssignments[day] = [period];
            }
        }
        return subject;
    }
    /** Policy 3: Split/rotation schedule mid-week */
    assignSplitSchedule(subject, splitByDay) {
        if (!subject.splitAssignments)
            subject.splitAssignments = {};
        for (const [day, periods] of Object.entries(splitByDay)) {
            const dayEnum = day;
            if (!subject.splitAssignments[dayEnum]) {
                subject.splitAssignments[dayEnum] = [];
            }
            subject.splitAssignments[dayEnum].push(subject.name);
        }
        return subject;
    }
    /** Policy 4: Special Friday schedule */
    assignFridaySchedule(subject, fridayPeriods) {
        if (!subject.periodAssignments)
            subject.periodAssignments = {};
        if (this.config.fridayContiguousBlocks && fridayPeriods.length >= 2) {
            const sorted = [...fridayPeriods].sort((a, b) => a - b);
            let isContiguous = true;
            for (let i = 1; i < sorted.length; i++) {
                if (sorted[i] !== sorted[i - 1] + 1) {
                    isContiguous = false;
                    break;
                }
            }
            if (isContiguous) {
                subject.periodAssignments[Day.FRI] = sorted;
            }
        }
        else {
            subject.periodAssignments[Day.FRI] = fridayPeriods;
        }
        return subject;
    }
    /** Policy 5: HGP - Homeroom Guidance Program on Friday */
    generateHGPSchedule(gradeLevels, advisers, classroomsByGrade) {
        const hgpSchedules = [];
        for (const grade of gradeLevels) {
            const adviser = advisers.get(grade);
            const classroom = classroomsByGrade.get(grade);
            if (!adviser || !classroom) {
                console.warn(`No adviser or classroom configured for grade ${grade}`);
                continue;
            }
            const availablePeriods = this.getAvailablePeriodsForAdviser(adviser, Day.FRI);
            if (availablePeriods.length === 0) {
                console.warn(`No available periods for HGP adviser of grade ${grade}`);
                continue;
            }
            const assignedPeriod = availablePeriods[0];
            hgpSchedules.push({
                gradeLevel: grade,
                day: Day.FRI,
                period: assignedPeriod,
                duration: 1,
                teacher: adviser,
                classroom: classroom
            });
        }
        return hgpSchedules;
    }
    getAvailablePeriodsForAdviser(adviser, day) {
        const available = [];
        const dayAvailability = adviser.availability[day];
        if (dayAvailability && dayAvailability.length > 0) {
            for (let p = 0; p < dayAvailability.length; p++) {
                if (dayAvailability[p]) {
                    available.push(p + 1); // 1-indexed periods
                }
            }
        }
        else {
            for (let p = 1; p <= 7; p++) {
                available.push(p);
            }
        }
        return available;
    }
    /** Policy 6: JHS subjects - "as is" per term but CRUD-able */
    validateJHSSubjects(subjects) {
        const errors = [];
        for (const subject of subjects) {
            if (subject.gradeLevel < 7 || subject.gradeLevel > 10) {
                errors.push(`Subject ${subject.code}: JHS grade level must be 7-10`);
            }
            if (subject.weeklyMeetings === undefined) {
                errors.push(`Subject ${subject.code}: weeklyMeetings not configured (Policy 1: Admin sets this)`);
            }
        }
        return { valid: errors.length === 0, errors };
    }
    /** Policy 7: SHS subjects - term-specific, manually managed per term */
    validateSHSSubjects(subjects, term) {
        const errors = [];
        for (const subject of subjects) {
            if (subject.gradeLevel < 11 || subject.gradeLevel > 12) {
                errors.push(`Subject ${subject.code}: SHS grade level must be 11-12`);
            }
            if (subject.term !== term) {
                errors.push(`Subject ${subject.code}: term must match working term`);
            }
            if (!subject.term) {
                errors.push(`Subject ${subject.code}: term must be specified (Policy 7: manual per term)`);
            }
        }
        return { valid: errors.length === 0, errors };
    }
    /** Generate complete weekly schedule implementing all policies */
    generateWeeklySchedule(subjects) {
        const conflicts = [];
        const daySchedules = [];
        const hgpSchedules = [];
        // Initialize day schedules (periods 1-7, Period 8 is admin activities)
        for (const day of [Day.MON, Day.TUE, Day.WED, Day.THU, Day.FRI]) {
            daySchedules.push({
                day,
                periods: new Map()
            });
        }
        // First pass: assign Mon-Thu periods for regular subjects
        for (const subject of subjects) {
            if (subject.isFridayOnly)
                continue;
            if (subject.weeklyMeetings <= 4 && !subject.isFridayOnly) {
                this.assignConsistentPeriods(subject, 1);
            }
        }
        // Second pass: assign specific periods considering conflicts
        for (const subject of subjects) {
            if (subject.isFridayOnly)
                continue;
            const meetingCount = subject.weeklyMeetings || 4;
            const daysToFill = [];
            if (subject.preferredDays && subject.preferredDays.length > 0) {
                daysToFill.push(...subject.preferredDays);
            }
            else {
                if (subject.schoolLevel === SchoolLevel.JHS) {
                    daysToFill.push(Day.MON, Day.TUE, Day.WED, Day.THU);
                }
                else if (subject.schoolLevel === SchoolLevel.SHS) {
                    daysToFill.push(Day.MON, Day.TUE, Day.WED, Day.THU, Day.FRI);
                }
            }
            for (let i = 0; i < meetingCount; i++) {
                const day = daysToFill[i % daysToFill.length];
                const period = this.findAvailablePeriod(subject, day, daySchedules);
                if (period !== null) {
                    const teacher = this.assignTeacher(subject, day, period, daySchedules);
                    const classroom = this.assignClassroom(subject, day, period, daySchedules);
                    if (teacher && classroom) {
                        const dayIndex = this.getDayIndex(day);
                        if (!daySchedules[dayIndex].periods) {
                            daySchedules[dayIndex].periods = new Map();
                        }
                        daySchedules[dayIndex].periods.set(period, {
                            subject,
                            teacher,
                            classroom
                        });
                        if (!subject.periodAssignments)
                            subject.periodAssignments = {};
                        if (!subject.periodAssignments[day]) {
                            subject.periodAssignments[day] = [];
                        }
                        subject.periodAssignments[day].push(period);
                    }
                }
            }
        }
        // Policy 4: Assign Friday schedules (including 2-period blocks and HGP)
        const fridaySubjects = subjects.filter(s => s.isFridayOnly ||
            (s.preferredDays && s.preferredDays.includes(Day.FRI)));
        for (const subject of fridaySubjects) {
            const meetingCount = subject.weeklyMeetings ||
                (subject.schoolLevel === SchoolLevel.JHS ? 4 : 5);
            const fridayPeriods = this.calculateFridayPeriods(subject, meetingCount);
            for (let i = 0; i < fridayPeriods.length; i++) {
                const period = fridayPeriods[i];
                const teacher = this.assignTeacher(subject, Day.FRI, period, daySchedules);
                const classroom = this.assignClassroom(subject, Day.FRI, period, daySchedules);
                if (teacher && classroom) {
                    daySchedules[this.getDayIndex(Day.FRI)].periods.set(period, {
                        subject,
                        teacher,
                        classroom
                    });
                }
            }
        }
        // Policy 5: Generate HGP schedules per grade level
        const gradeLevels = [7, 8, 9, 10, 11, 12];
        const advisers = new Map();
        const classroomsByGrade = new Map();
        for (let i = 0; i < subjects.length; i++) {
            const subj = subjects[i];
            if (subj.hgpGradeLevel && !advisers.has(subj.hgpGradeLevel)) {
                const potentialAdviser = this.teacherPool.find(t => t.gradeLevels.includes(subj.schoolLevel));
                if (potentialAdviser) {
                    advisers.set(subj.hgpGradeLevel, potentialAdviser);
                    classroomsByGrade.set(subj.hgpGradeLevel, this.classroomPool[i % this.classroomPool.length]);
                }
            }
        }
        hgpSchedules.push(...this.generateHGPSchedule(gradeLevels, advisers, classroomsByGrade));
        return {
            schoolLevel: subjects[0]?.schoolLevel || SchoolLevel.JHS,
            term: subjects[0]?.term || Term.FIRST,
            schoolYear: subjects[0]?.schoolYear || "2026-2027",
            subjects,
            daySchedules: daySchedules.filter(s => s.periods.size > 0),
            conflicts,
            hgpSchedules
        };
    }
    getDayIndex(day) {
        const order = [Day.MON, Day.TUE, Day.WED, Day.THU, Day.FRI];
        return order.indexOf(day);
    }
    findAvailablePeriod(subject, day, daySchedules) {
        const schedule = daySchedules[this.getDayIndex(day)];
        const assignedPeriods = Array.from(schedule.periods.keys());
        for (let p = 1; p <= 7; p++) {
            if (!assignedPeriods.includes(p)) {
                return p;
            }
        }
        return null;
    }
    assignTeacher(subject, day, period, daySchedules) {
        const preferredLearningArea = this.getSubjectLearningArea(subject);
        for (const teacher of this.teacherPool) {
            if (!teacher.specializations.includes(preferredLearningArea))
                continue;
            const dayAvail = teacher.availability[day];
            if (!dayAvail || period > dayAvail.length || !dayAvail[period - 1])
                continue;
            const alreadyAssigned = Array.from(daySchedules[this.getDayIndex(day)].periods.values())
                .some(s => s.teacher.id === teacher.id);
            if (alreadyAssigned)
                continue;
            return teacher;
        }
        return null;
    }
    getSubjectLearningArea(subject) {
        const areaMap = {
            "TLE": "Technology and Livelihood Education",
            "ESP": "Edukasyon sa Pagpapakatao",
            "Math": "Mathematics",
            "English": "English",
            "Science": "Science",
            "Araling Panlipunan": "Social Studies",
            "Filipino": "Filipino",
            "Physical Education": "PE"
        };
        return areaMap[subject.code] || "General";
    }
    assignClassroom(subject, day, period, daySchedules) {
        const schedule = daySchedules[this.getDayIndex(day)];
        const assignedRooms = Array.from(schedule.periods.keys())
            .map(k => schedule.periods.get(k)?.classroom?.id)
            .filter((id) => id !== undefined);
        for (const classroom of this.classroomPool) {
            if (assignedRooms.includes(classroom.id))
                continue;
            if (classroom.gradeLevels && classroom.gradeLevels.includes(subject.gradeLevel)) {
                return classroom;
            }
        }
        return null;
    }
    calculateFridayPeriods(subject, meetingCount) {
        if (meetingCount <= 2) {
            return [1 + Math.floor(Math.random() * 6)];
        }
        if (meetingCount === 4 && this.config.fridayContiguousBlocks) {
            return [1, 2, 4, 5]; // Two blocks: periods 1-2 and 4-5
        }
        if (meetingCount === 5 && this.config.fridayContiguousBlocks) {
            return [1, 2, 3, 5, 6]; // Block 1-3 and isolated 5-6
        }
        const periods = [];
        for (let i = 1; i <= meetingCount && i <= 7; i++) {
            periods.push(i);
        }
        return periods;
    }
}

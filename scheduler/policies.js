/**
 * ATLAS Scheduler - Policy Validation
 * Validates that all scheduling policies from the specification are being followed
 */
import { SchoolLevel, Day } from "./models";
/**
 * Validate Policy 1: Admin-configurable meetings per week (not hardcoded 4x)
 */
export function validatePolicy1_MeetingsPerWeek(subjects) {
    const conflicts = [];
    for (const subject of subjects) {
        // Check if weeklyMeetings is configured
        if (subject.weeklyMeetings === undefined) {
            conflicts.push({
                id: `conflict-${subject.id}-001`,
                type: "POLICY_VIOLATION",
                severity: "ERROR",
                description: `Subject ${subject.code}: weeklyMeetings not configured. Policy 1 requires Admin to decide meetings per week (4, 5, or other).`,
                suggestedSolution: "Admin should configure weeklyMeetings per subject based on curriculum requirements."
            });
        }
        // Check if the configured meetings make sense for the school level
        if (subject.schoolLevel === SchoolLevel.JHS && subject.weeklyMeetings > 5) {
            conflicts.push({
                id: `conflict-${subject.id}-002`,
                type: "POLICY_VIOLATION",
                severity: "WARNING",
                description: `Subject ${subject.code}: JHS typically has ${subject.weeklyMeetings} meetings/week. Policy 1 allows Admin to configure, but >5 may not match MATATAG curriculum.`,
                suggestedSolution: "Review if JHS subject truly needs >5 weekly meetings, or adjust to 4-5 range."
            });
        }
        if (subject.schoolLevel === SchoolLevel.SHS && subject.weeklyMeetings < 5) {
            conflicts.push({
                id: `conflict-${subject.id}-003`,
                type: "POLICY_VIOLATION",
                severity: "WARNING",
                description: `Subject ${subject.code}: SHS typically has 5 meetings/week (Mon-Fri). Policy 1 allows Admin configuration, but ${subject.weeklyMeetings} may be insufficient.`,
                suggestedSolution: "Verify SHS subject weekly meeting count. Admin may configure 5 days per week."
            });
        }
    }
    return conflicts;
}
/**
 * Validate Policy 2: Consistent period (Mon-Thu) for same pattern
 */
export function validatePolicy2_ConsistentPeriodMonThu(subjects) {
    const conflicts = [];
    for (const subject of subjects) {
        if (subject.isFridayOnly)
            continue; // Skip Friday-only subjects
        const meetings = subject.weeklyMeetings || 0;
        // Policy 2: If subject meets 4x Mon-Thu, should have consistent period numbers
        if (meetings === 4 && !subject.isFridayOnly) {
            // Check that all 4 assignments are Mon-Thu with same period logic
            const monPeriods = subject.periodAssignments?.[Day.MON];
            const tuePeriods = subject.periodAssignments?.[Day.TUE];
            const wedPeriods = subject.periodAssignments?.[Day.WED];
            const thuPeriods = subject.periodAssignments?.[Day.THU];
            // Simple check: if all 4 days have period assignments, they should be consistent
            if (monPeriods && tuePeriods && wedPeriods && thuPeriods) {
                // They should all have the same period number(s)
                const monPeriod = typeof monPeriods[0] === 'number' ? monPeriods[0] : null;
                const tuePeriod = typeof tuePeriods[0] === 'number' ? tuePeriods[0] : null;
                const wedPeriod = typeof wedPeriods[0] === 'number' ? wedPeriods[0] : null;
                const thuPeriod = typeof thuPeriods[0] === 'number' ? thuPeriods[0] : null;
                if (monPeriod !== tuePeriod || monPeriod !== wedPeriod || monPeriod !== thuPeriod) {
                    conflicts.push({
                        id: `conflict-${subject.id}-004`,
                        type: "POLICY_VIOLATION",
                        severity: "ERROR",
                        description: `Subject ${subject.code}: Policy 2 violated - same-period pattern Mon-Thu not maintained. Mon=${monPeriod}, Tue=${tuePeriod}, Wed=${wedPeriod}, Thu=${thuPeriod}`,
                        suggestedSolution: "Reassign subject to consistent period numbers across Monday-Thursday."
                    });
                }
            }
        }
    }
    return conflicts;
}
/**
 * Validate Policy 3: Split/rotation schedule mid-week
 * Same time slot but different subject on different days
 */
export function validatePolicy3_SplitSchedule(subjects) {
    const conflicts = [];
    // Check for subjects with split assignments
    for (const subject of subjects) {
        if (!subject.splitAssignments)
            continue;
        // Validate that split assignments are properly configured
        // e.g., period 7: TLE Mon-Tue, ESP Wed-Thu
        for (const [day, assignedSubjects] of Object.entries(subject.splitAssignments)) {
            if (assignedSubjects.length === 0) {
                conflicts.push({
                    id: `conflict-${subject.id}-005`,
                    type: "POLICY_VIOLATION",
                    severity: "WARNING",
                    description: `Subject ${subject.code}: Split assignment for ${day} has no subjects listed.`,
                    suggestedSolution: "Configure split assignments with subjects for each day."
                });
            }
        }
    }
    return conflicts;
}
/**
 * Validate Policy 4: Friday-only schedule with contiguous blocks and HGP
 */
export function validatePolicy4_FridaySchedule(subjects) {
    const conflicts = [];
    for (const subject of subjects) {
        // Policy 4: Check Friday-only subjects have Friday assignments
        if (subject.isFridayOnly) {
            const fridayPeriods = subject.periodAssignments?.[Day.FRI];
            if (!fridayPeriods || fridayPeriods.length === 0) {
                conflicts.push({
                    id: `conflict-${subject.id}-006`,
                    type: "POLICY_VIOLATION",
                    severity: "ERROR",
                    description: `Subject ${subject.code}: isFridayOnly=true but no Friday periods assigned.`,
                    suggestedSolution: "Assign Friday periods for this Friday-only subject."
                });
            }
        }
        // Policy 4: Check that Friday can have contiguous 2-period blocks
        // and that the pattern differs from Mon-Thu
        const fridayPeriods = subject.periodAssignments?.[Day.FRI];
        if (fridayPeriods && fridayPeriods.length > 0) {
            // Check if periods are contiguous (for 2-block pattern)
            const sorted = [...fridayPeriods].sort((a, b) => a - b);
            let isContiguous = true;
            for (let i = 1; i < sorted.length; i++) {
                if (sorted[i] !== sorted[i - 1] + 1) {
                    isContiguous = false;
                    break;
                }
            }
            // Policy 4: Friday pattern should be allowed to differ from Mon-Thu
            // This is more of a configuration check - ensure admin knows Friday can differ
            if (!isContiguous && sorted.length >= 2) {
                // Non-contiguous Friday periods - still valid but note it
                conflicts.push({
                    id: `conflict-${subject.id}-007`,
                    type: "WARNING",
                    severity: "INFO",
                    description: `Subject ${subject.code}: Friday periods ${sorted.join(', ')} are not contiguous. Policy 4 allows contiguous 2-period blocks on Friday.`,
                    suggestedSolution: "Consider configuring contiguous 2-period blocks on Friday if desired."
                });
            }
        }
    }
    return conflicts;
}
/**
 * Validate Policy 5: HGP per grade level, flexible (not fixed/hardcoded)
 */
export function validatePolicy5_HGPPerGrade(hgpSchedules, gradeLevels) {
    const conflicts = [];
    // Check that HGP schedules exist for all grade levels
    const scheduledGrades = new Set(hgpSchedules.map(s => s.gradeLevel));
    for (const grade of gradeLevels) {
        if (!scheduledGrades.has(grade)) {
            conflicts.push({
                id: `conflict-hgp-${grade}-001`,
                type: "POLICY_VIOLATION",
                severity: "ERROR",
                description: `HGP: No schedule found for Grade ${grade}. Policy 5 requires HGP per grade level on Friday.`,
                suggestedSolution: `Assign HGP schedule for Grade ${grade} with teacher/adviser availability-based period.`
            });
        }
    }
    // Policy 5: Check that HGP time is NOT the same for all grade levels (should be flexible)
    const periodsUsed = hgpSchedules.map(s => s.period);
    const uniquePeriods = new Set(periodsUsed);
    // If all grade levels have the same period, that's a potential violation of "not fixed/hardcoded"
    if (hgpSchedules.length > 1 && uniquePeriods.size === 1) {
        const singlePeriod = Array.from(uniquePeriods)[0];
        conflicts.push({
            id: `conflict-hgp-${singlePeriod}-002`,
            type: "POLICY_VIOLATION",
            severity: "WARNING",
            description: `HGP: All grade levels assigned to period ${singlePeriod}. Policy 5 requires flexible assignment per grade based on teacher/adviser availability, not fixed time slot.`,
            suggestedSolution: "Reassign HGP periods per grade based on individual adviser availability, not fixed slot."
        });
    }
    return conflicts;
}
/**
 * Validate Policy 6: JHS subjects - "as is" per term but CRUD operable
 */
export function validatePolicy6_JHSCRUD(subjects) {
    const conflicts = [];
    for (const subject of subjects) {
        if (subject.schoolLevel !== SchoolLevel.JHS)
            continue;
        // Policy 6: JHS grade level should be 7-10
        if (subject.gradeLevel < 7 || subject.gradeLevel > 10) {
            conflicts.push({
                id: `conflict-${subject.id}-008`,
                type: "POLICY_VIOLATION",
                severity: "ERROR",
                description: `Subject ${subject.code}: JHS grade level ${subject.gradeLevel} must be 7-10.`,
                suggestedSolution: "Set grade level to 7, 8, 9, or 10 for JHS."
            });
        }
        // Policy 6: weeklyMeetings should be configured (Policy 1)
        if (subject.weeklyMeetings === undefined) {
            conflicts.push({
                id: `conflict-${subject.id}-009`,
                type: "POLICY_VIOLATION",
                severity: "ERROR",
                description: `Subject ${subject.code}: weeklyMeetings not configured. Policy 6 requires Admin to configure meetings per week.`,
                suggestedSolution: "Admin should set weeklyMeetings per subject (4, 5, or other as decided)."
            });
        }
    }
    return conflicts;
}
/**
 * Validate Policy 7: SHS subjects - term-specific, manually managed per term
 */
export function validatePolicy7_SHSTermSpecific(subjects, workingTerm) {
    const conflicts = [];
    for (const subject of subjects) {
        if (subject.schoolLevel !== SchoolLevel.SHS)
            continue;
        // Policy 7: Term must be specified
        if (!subject.term) {
            conflicts.push({
                id: `conflict-${subject.id}-010`,
                type: "POLICY_VIOLATION",
                severity: "ERROR",
                description: `Subject ${subject.code}: term not specified. Policy 7 requires SHS subjects to be term-specific.`,
                suggestedSolution: "Admin should specify term for each SHS subject (not auto-copied from previous term)."
            });
        }
        else if (subject.term !== workingTerm) {
            conflicts.push({
                id: `conflict-${subject.id}-011`,
                type: "POLICY_VIOLATION",
                severity: "ERROR",
                description: `Subject ${subject.code}: term (${subject.term}) doesn't match working term (${workingTerm}). Policy 7: SHS subjects are manually managed per term.`,
                suggestedSolution: "Admin should reassign subject to correct term or update working term."
            });
        }
        // Policy 7: SHS grade level should be 11-12
        if (subject.gradeLevel < 11 || subject.gradeLevel > 12) {
            conflicts.push({
                id: `conflict-${subject.id}-012`,
                type: "POLICY_VIOLATION",
                severity: "ERROR",
                description: `Subject ${subject.code}: SHS grade level must be 11-12.`,
                suggestedSolution: "Set grade level to 11 or 12 for SHS."
            });
        }
    }
    return conflicts;
}
/**
 * Comprehensive policy validation
 */
export function validateAllPolicies(subjects, workingTerm, hgpSchedules, gradeLevels) {
    const allConflicts = [];
    allConflicts.push(...validatePolicy1_MeetingsPerWeek(subjects));
    allConflicts.push(...validatePolicy2_ConsistentPeriodMonThu(subjects));
    allConflicts.push(...validatePolicy3_SplitSchedule(subjects));
    allConflicts.push(...validatePolicy4_FridaySchedule(subjects));
    allConflicts.push(...validatePolicy5_HGPPerGrade(hgpSchedules, gradeLevels));
    allConflicts.push(...validatePolicy6_JHSCRUD(subjects));
    allConflicts.push(...validatePolicy7_SHSTermSpecific(subjects, workingTerm));
    return allConflicts;
}

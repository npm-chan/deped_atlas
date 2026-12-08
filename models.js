/**
 * ATLAS Scheduler - Core Models
 * Based on specifications from live app + user policy requirements
 */
export var SchoolLevel;
(function (SchoolLevel) {
    SchoolLevel[SchoolLevel["JHS"] = 0] = "JHS";
    SchoolLevel[SchoolLevel["SHS"] = 1] = "SHS";
})(SchoolLevel || (SchoolLevel = {}));
export var Term;
(function (Term) {
    Term["FIRST"] = "1st";
    Term["SECOND"] = "2nd";
    Term["THIRD"] = "3rd";
    Term["FOURTH"] = "4th";
})(Term || (Term = {}));
export var Day;
(function (Day) {
    Day["MON"] = "Monday";
    Day["TUE"] = "Tuesday";
    Day["WED"] = "Wednesday";
    Day["THU"] = "Thursday";
    Day["FRI"] = "Friday";
})(Day || (Day = {}));
export var SubjectType;
(function (SubjectType) {
    SubjectType[SubjectType["CORE"] = 0] = "CORE";
    SubjectType[SubjectType["SPECIALIZED"] = 1] = "SPECIALIZED";
    SubjectType[SubjectType["ELECTIVE"] = 2] = "ELECTIVE";
})(SubjectType || (SubjectType = {}));
export var SchedulePattern;
(function (SchedulePattern) {
    SchedulePattern[SchedulePattern["REGULAR"] = 0] = "REGULAR";
    SchedulePattern[SchedulePattern["SPLIT"] = 1] = "SPLIT";
    SchedulePattern[SchedulePattern["FRIDAY_ONLY"] = 2] = "FRIDAY_ONLY";
    SchedulePattern[SchedulePattern["HGP"] = 3] = "HGP";
})(SchedulePattern || (SchedulePattern = {}));

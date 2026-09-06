package ldtk.rules;

/**
	Constants shared by every consumer of the auto-layer rule engine.
	Rule pattern cell encoding: 0 = ignored, +v = IntGrid value v required, -v = value v forbidden,
	+/-ANYTHING = any value / no value, (groupUid+1)*GROUP_VALUE_BASE = any value of an IntGrid group.
**/
class RuleConst {
	/** Special pattern value meaning "any IntGrid value" (positive) or "no IntGrid value" (negative) **/
	public static inline var ANYTHING = 1000001;

	/** Largest supported pattern size (must be odd) **/
	public static inline var MAX_PATTERN_SIZE = 9;

	/** Half of MAX_PATTERN_SIZE, used to expand recompute rectangles **/
	public static inline var MAX_RADIUS = 4;

	/** Pattern values above this encode IntGrid groups **/
	public static inline var GROUP_VALUE_BASE = 1000;

	/** Size (in cells) of the square areas used by the IntGrid value prefilter **/
	public static inline var AREA_SIZE = 10;

	public static inline function groupUidFromRuleValue(ruleValue:Int) : Int {
		return Std.int(ruleValue/GROUP_VALUE_BASE) - 1;
	}

	public static inline function ruleValueFromGroupUid(groupUid:Int) : Int {
		return groupUid<0 ? -1 : (groupUid+1) * GROUP_VALUE_BASE;
	}

	public static inline function isGroupValue(absValue:Int) : Bool {
		return absValue>=GROUP_VALUE_BASE && absValue!=ANYTHING;
	}

	public static inline function isValidPatternSize(size:Int) : Bool {
		return size>=1 && size<=MAX_PATTERN_SIZE && size%2!=0;
	}
}

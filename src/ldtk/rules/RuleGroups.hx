package ldtk.rules;

/** The rule group fields needed at compute time (structural, so the editor group class fits as is) **/
typedef RuleGroupInfo = {
	var uid : Int;
	var active : Bool;
	var isOptional : Bool;
	var requiredBiomeValues : Array<String>;
	var biomeRequirementMode : Int;
}

class RuleGroups {
	/**
		TRUE if the rules of this group apply to a layer instance.
		`biomeValues` are the enum value ids of the level biome field (null if the layer has no biome field or the level has no value).
		`optionalRules` are the uids of the optional groups enabled in this layer instance.
	**/
	public static function isGroupApplied(g:RuleGroupInfo, biomeValues:Null<Array<String>>, optionalRules:Map<Int,Bool>) : Bool {
		if( g.active && g.requiredBiomeValues.length>0 && biomeValues!=null ) {
			switch g.biomeRequirementMode {
				case 0: // OR
					for( v in biomeValues )
					for( bid in g.requiredBiomeValues )
						if( v==bid )
							return true;
					return false;

				case 1: // AND
					var matches = 0;
					for( bid in g.requiredBiomeValues ) {
						for( v in biomeValues )
							if( v==bid ) {
								matches++;
								break;
							}
					}
					return matches>=g.requiredBiomeValues.length;

				case _:
					return false;
			}
		}
		return isGroupEnabled(g, optionalRules);
	}

	/** An optional group enabled in the layer instance applies even if the group itself is inactive **/
	public static inline function isGroupEnabled(g:RuleGroupInfo, optionalRules:Map<Int,Bool>) : Bool {
		return g.active && !g.isOptional || optionalRules.exists(g.uid);
	}
}

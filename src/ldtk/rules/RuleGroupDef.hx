package ldtk.rules;

/** A group of rules, as needed at compute time. Satisfies `RuleGroups.RuleGroupInfo`. **/
class RuleGroupDef {
	public var uid : Int;
	public var name : String;
	public var active = true;
	public var isOptional = false;
	public var requiredBiomeValues : Array<String> = [];
	public var biomeRequirementMode = 0;
	public var rules : Array<RuleDef> = [];

	public function new(uid:Int, name:String) {
		this.uid = uid;
		this.name = name;
	}

	public static function fromJson(json:ldtk.Json.AutoLayerRuleGroupJson) : RuleGroupDef {
		var j : Dynamic = json;
		var g = new RuleGroupDef( j.uid==null ? -1 : Std.int(j.uid), j.name==null ? "" : Std.string(j.name) );
		g.active = j.active==null ? true : j.active==true;
		g.isOptional = j.isOptional==true;
		g.biomeRequirementMode = j.biomeRequirementMode==null ? 0 : Std.int(j.biomeRequirementMode);
		if( j.requiredBiomeValues!=null )
			for( v in (j.requiredBiomeValues:Array<Dynamic>) )
				g.requiredBiomeValues.push( Std.string(v) );
		if( j.rules!=null )
			for( rj in (j.rules:Array<Dynamic>) )
				g.rules.push( RuleDef.fromJson(rj) );
		return g;
	}
}

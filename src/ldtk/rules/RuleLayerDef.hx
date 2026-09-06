package ldtk.rules;

/**
	The layer definition data needed to run rules, built from `ldtk.Json.LayerDefJson`.
	Used by runtime consumers and tests; the LDtk editor uses its own layer definition class.
**/
class RuleLayerDef {
	public var uid : Int;
	public var identifier : String;
	public var isIntGrid : Bool;
	public var isAutoLayer : Bool; // "AutoLayer" type: rules read another IntGrid layer
	public var gridSize : Int;
	public var tilePivotX : Float = 0;
	public var tilePivotY : Float = 0;
	public var tilesetDefUid : Null<Int>;
	public var autoSourceLayerDefUid : Null<Int>;
	public var biomeFieldUid : Null<Int>;
	public var autoTilesKilledByOtherLayerUid : Null<Int>;
	public var groups : Array<RuleGroupDef> = [];

	/** valueGroupUids[intGridValue] = group uid, or -1 **/
	public var valueGroupUids : haxe.ds.Vector<Int>;

	public function new(uid:Int) {
		this.uid = uid;
		valueGroupUids = ArrayRuleSource.makeGroupTable([]);
	}

	public static function fromJson(json:ldtk.Json.LayerDefJson) : RuleLayerDef {
		var j : Dynamic = json; // dynamic access: typed Int/Float fields can't be null on static targets
		var ld = new RuleLayerDef( Std.int(j.uid) );
		ld.identifier = Std.string(j.identifier);
		var type = Std.string(j.type);
		ld.isIntGrid = type=="IntGrid";
		ld.isAutoLayer = type=="AutoLayer";
		ld.gridSize = Std.int(j.gridSize);
		ld.tilePivotX = j.tilePivotX==null ? 0. : (j.tilePivotX:Float);
		ld.tilePivotY = j.tilePivotY==null ? 0. : (j.tilePivotY:Float);
		ld.tilesetDefUid = j.tilesetDefUid==null ? null : Std.int(j.tilesetDefUid);
		ld.autoSourceLayerDefUid = j.autoSourceLayerDefUid==null ? null : Std.int(j.autoSourceLayerDefUid);
		ld.biomeFieldUid = j.biomeFieldUid==null ? null : Std.int(j.biomeFieldUid);
		ld.autoTilesKilledByOtherLayerUid = j.autoTilesKilledByOtherLayerUid==null ? null : Std.int(j.autoTilesKilledByOtherLayerUid);

		var values = [];
		if( j.intGridValues!=null )
			for( iv in (j.intGridValues:Array<Dynamic>) )
				values.push({ value: Std.int(iv.value), groupUid: iv.groupUid==null ? 0 : Std.int(iv.groupUid) });
		ld.valueGroupUids = ArrayRuleSource.makeGroupTable(values);

		if( j.autoRuleGroups!=null )
			for( gj in (j.autoRuleGroups:Array<Dynamic>) )
				ld.groups.push( RuleGroupDef.fromJson(gj) );

		return ld;
	}

	public inline function getGroupUidOfValue(v:Int) : Int {
		return v>0 && v<valueGroupUids.length ? valueGroupUids[v] : -1;
	}

	/** Same gate as the LDtk editor: rules only run if the layer has a tileset (and a source layer for AutoLayer types) **/
	public function rulesCanBeUsed() : Bool {
		if( !(isIntGrid && tilesetDefUid!=null || isAutoLayer) )
			return false;
		if( tilesetDefUid==null )
			return false;
		if( isAutoLayer && autoSourceLayerDefUid==null )
			return false;
		return true;
	}

	/** Active rules of applied groups, in evaluation order (groups first to last, rules first to last). `out` is reused when given. **/
	public function rulesInEvalOrder(biomeValues:Null<Array<String>>, optionalRules:Map<Int,Bool>, ?out:Array<RuleDef>) : Array<RuleDef> {
		if( out==null )
			out = [];
		else
			out.resize(0);
		for( g in groups )
			if( RuleGroups.isGroupApplied(g, biomeValues, optionalRules) )
				for( r in g.rules )
					if( r.active )
						out.push(r);
		return out;
	}

	/** Same rules in display order: the exact reverse of the evaluation order (first evaluated rule is rendered on top) **/
	public function rulesInDisplayOrder(biomeValues:Null<Array<String>>, optionalRules:Map<Int,Bool>, ?out:Array<RuleDef>) : Array<RuleDef> {
		if( out==null )
			out = [];
		else
			out.resize(0);
		var gi = groups.length-1;
		while( gi>=0 ) {
			var g = groups[gi];
			if( RuleGroups.isGroupApplied(g, biomeValues, optionalRules) ) {
				var ri = g.rules.length-1;
				while( ri>=0 ) {
					if( g.rules[ri].active )
						out.push( g.rules[ri] );
					ri--;
				}
			}
			gi--;
		}
		return out;
	}
}

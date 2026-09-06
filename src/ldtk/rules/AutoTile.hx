package ldtk.rules;

/** One tile produced by an auto-layer rule. x/y are pixel coordinates relative to the layer (layer offsets excluded). **/
typedef AutoTile = {
	var x : Int;
	var y : Int;
	var srcX : Int;
	var srcY : Int;
	var tid : Int;
	var flips : Int;
	var a : Float;
}

/** Editor style cache: < ruleUid, < coordId, tiles > > **/
typedef AutoTileCache = Map<Int, Map<Int, Array<AutoTile>>>;

/** A tile with its origin, as produced by `RuleEngine.flatten` **/
typedef FlatAutoTile = {
	var ruleUid : Int;
	var coordId : Int;
	var tile : AutoTile;
}

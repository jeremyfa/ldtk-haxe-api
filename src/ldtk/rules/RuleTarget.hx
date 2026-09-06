package ldtk.rules;

/**
	The auto-layer receiving the tiles: geometry, random seed, and cells killed by another layer.
**/
interface RuleTarget {
	function getSeed() : Int;
	function getGridSize() : Int;
	function getTilePivotX() : Float;
	function getTilePivotY() : Float;
	function getWidth() : Int;
	function getHeight() : Int;

	/** TRUE if no auto tile may be rendered in this cell (LDtk `autoTilesKilledByOtherLayerUid` feature) **/
	function isCellKilled(cx:Int, cy:Int) : Bool;
}

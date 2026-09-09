package ldtk.rules;

/**
	`RuleSource` over a flat IntGrid array (same layout as the `intGridCsv` JSON field: row major, 0 = empty).
	Keeps per-area value counters so that the engine prefilter can skip irrelevant rules, exactly like the LDtk editor does.
	IntGrid groups are counted under their rule value `(groupUid+1)*1000`.
**/
class ArrayRuleSource implements RuleSource {
	public var intGrid(default,null) : Array<Int>;
	public var cWid(default,null) : Int;
	public var cHei(default,null) : Int;

	/** valueGroupUids[value] = group uid of the IntGrid value, or -1 (index 0 unused) **/
	var valueGroupUids : haxe.ds.Vector<Int>;

	var areaCols : Int;
	var areaRows : Int;
	var areaCounts : Map<Int, haxe.ds.Vector<Int>> = new Map(); // < value or group value, count per area >
	var layerCounts : Map<Int, Int> = new Map();

	public function new(intGrid:Array<Int>, cWid:Int, cHei:Int, valueGroupUids:haxe.ds.Vector<Int>) {
		this.intGrid = intGrid;
		this.cWid = cWid;
		this.cHei = cHei;
		this.valueGroupUids = valueGroupUids;
		areaCols = Std.int( (cWid + RuleConst.AREA_SIZE - 1) / RuleConst.AREA_SIZE );
		areaRows = Std.int( (cHei + RuleConst.AREA_SIZE - 1) / RuleConst.AREA_SIZE );
		recount();
	}

	/** Build a value to group table from a list of (value, groupUid) pairs **/
	public static function makeGroupTable(values:Array<{ value:Int, groupUid:Int }>) : haxe.ds.Vector<Int> {
		var v = new haxe.ds.Vector(RuleConst.GROUP_VALUE_BASE);
		for( i in 0...v.length )
			v[i] = -1;
		for( iv in values )
			if( iv.value>0 && iv.value<v.length )
				v[iv.value] = iv.groupUid;
		return v;
	}

	public inline function getWidth() return cWid;
	public inline function getHeight() return cHei;

	public inline function getIntGrid(cx:Int, cy:Int) : Int {
		return intGrid[cx + cy*cWid];
	}

	public inline function getGroupUidOfValue(v:Int) : Int {
		return v>0 && v<valueGroupUids.length ? valueGroupUids[v] : -1;
	}

	public function containsIntGridValueOrGroup(v:Int) : Bool {
		return layerCounts.exists(v);
	}

	public function hasIntGridValueInArea(v:Int, cx:Int, cy:Int) : Bool {
		var counts = areaCounts.get(v);
		if( counts==null )
			return false;
		var acx = Std.int(cx / RuleConst.AREA_SIZE);
		var acy = Std.int(cy / RuleConst.AREA_SIZE);
		if( cx<0 || cy<0 || acx>=areaCols || acy>=areaRows )
			return false;
		return counts[acx + acy*areaCols] > 0;
	}

	/** Change a cell value and keep the prefilter counters up to date **/
	public function setIntGrid(cx:Int, cy:Int, v:Int) {
		if( cx<0 || cy<0 || cx>=cWid || cy>=cHei )
			return;
		var old = intGrid[cx + cy*cWid];
		if( old==v )
			return;
		intGrid[cx + cy*cWid] = v;
		if( old!=0 )
			changeCount(old, cx, cy, -1);
		if( v!=0 )
			changeCount(v, cx, cy, 1);
	}

	/** Recount everything from the current `intGrid` content (existing counters are reused, not reallocated) **/
	public function recount() {
		for( counts in areaCounts )
			for( i in 0...counts.length )
				counts[i] = 0;
		layerCounts.clear();
		for( cy in 0...cHei )
		for( cx in 0...cWid ) {
			var v = intGrid[cx + cy*cWid];
			if( v!=0 )
				changeCount(v, cx, cy, 1);
		}
	}

	/**
		Recount only the areas intersecting a rectangle of cells. Use it after the shared `intGrid` array was modified
		directly (not through `setIntGrid`) in that rectangle.
	**/
	public function recountRect(cx:Int, cy:Int, wid:Int, hei:Int) {
		if( wid<=0 || hei<=0 )
			return;
		var ax0 = imax( 0, Std.int(cx / RuleConst.AREA_SIZE) );
		var ax1 = imin( areaCols-1, Std.int((cx + wid - 1) / RuleConst.AREA_SIZE) );
		var ay0 = imax( 0, Std.int(cy / RuleConst.AREA_SIZE) );
		var ay1 = imin( areaRows-1, Std.int((cy + hei - 1) / RuleConst.AREA_SIZE) );
		for( ay in ay0...ay1+1 )
		for( ax in ax0...ax1+1 )
			recountArea(ax, ay);
	}

	function recountArea(ax:Int, ay:Int) {
		var idx = ax + ay*areaCols;

		// Drop the current counters of this area
		for( v => counts in areaCounts ) {
			var c = counts[idx];
			if( c!=0 ) {
				counts[idx] = 0;
				addLayerCount(v, -c);
			}
		}

		// Recount its cells
		var x0 = ax * RuleConst.AREA_SIZE;
		var y0 = ay * RuleConst.AREA_SIZE;
		var x1 = imin( cWid, x0 + RuleConst.AREA_SIZE );
		var y1 = imin( cHei, y0 + RuleConst.AREA_SIZE );
		for( cy in y0...y1 )
		for( cx in x0...x1 ) {
			var v = intGrid[cx + cy*cWid];
			if( v!=0 )
				changeCount(v, cx, cy, 1);
		}
	}

	inline function imin(a:Int, b:Int) return a<b ? a : b;
	inline function imax(a:Int, b:Int) return a>b ? a : b;

	function changeCount(v:Int, cx:Int, cy:Int, delta:Int) {
		// Value
		changeSingleCount(v, cx, cy, delta);

		// Group of the value
		if( v<RuleConst.GROUP_VALUE_BASE ) {
			var groupUid = getGroupUidOfValue(v);
			if( groupUid>=0 )
				changeSingleCount( RuleConst.ruleValueFromGroupUid(groupUid), cx, cy, delta );
		}
	}

	function changeSingleCount(v:Int, cx:Int, cy:Int, delta:Int) {
		var counts = areaCounts.get(v);
		if( counts==null ) {
			if( delta<0 )
				return;
			counts = new haxe.ds.Vector(areaCols*areaRows);
			for( i in 0...counts.length )
				counts[i] = 0;
			areaCounts.set(v, counts);
		}
		var idx = Std.int(cx / RuleConst.AREA_SIZE) + Std.int(cy / RuleConst.AREA_SIZE) * areaCols;
		counts[idx] += delta;
		addLayerCount(v, delta);
	}

	function addLayerCount(v:Int, delta:Int) {
		var total = ( layerCounts.exists(v) ? layerCounts.get(v) : 0 ) + delta;
		if( total<=0 )
			layerCounts.remove(v);
		else
			layerCounts.set(v, total);
	}
}

package ldtk.rules;

import ldtk.rules.AutoTile;

/** Receives the tiles produced by the engine. Implementations must not allocate per tile in hot paths when possible. **/
interface AutoTileSink {
	/** Called before the tiles of a rule are added **/
	function beginRule(ruleUid:Int) : Void;

	function add(coordId:Int, x:Int, y:Int, srcX:Int, srcY:Int, tid:Int, flips:Int, a:Float) : Void;
}


/** Sink writing into an editor style `AutoTileCache` (one object per tile, editable per rule and per cell) **/
class MapAutoTileCache implements AutoTileSink {
	public var cache : AutoTileCache;
	var cur : Map<Int, Array<AutoTile>>;

	public function new(?cache:AutoTileCache) {
		this.cache = cache==null ? new Map() : cache;
	}

	public function beginRule(ruleUid:Int) {
		cur = cache.get(ruleUid);
		if( cur==null ) {
			cur = new Map();
			cache.set(ruleUid, cur);
		}
	}

	public function add(coordId:Int, x:Int, y:Int, srcX:Int, srcY:Int, tid:Int, flips:Int, a:Float) {
		var arr = cur.get(coordId);
		if( arr==null ) {
			arr = [];
			cur.set(coordId, arr);
		}
		arr.push({ x:x, y:y, srcX:srcX, srcY:srcY, tid:tid, flips:flips, a:a });
	}
}


/**
	Flat, reusable tile buffer for runtime use: `STRIDE` ints per tile, no object per tile.
	Layout per tile: ruleUid, coordId, tid, flips, x, y, srcX, srcY, alpha*4096.
	Tiles are stored rule by rule, in the order they were produced; `segment*` accessors give the range of each rule.
	The buffer keeps its capacity between `reset()` calls.
**/
class FlatTileBuffer implements AutoTileSink {
	public static inline var STRIDE = 9;

	public var data : Array<Int> = [];

	/** Number of ints in use **/
	public var length(default,null) = 0;

	public var tileCount(get,never) : Int;
	inline function get_tileCount() return Std.int(length / STRIDE);

	public var segmentCount(default,null) = 0;
	var segRuleUid : Array<Int> = [];
	var segStart : Array<Int> = [];
	var curRuleUid = 0;

	public function new() {}

	public function reset() {
		length = 0;
		segmentCount = 0;
	}

	public function beginRule(ruleUid:Int) {
		curRuleUid = ruleUid;
		segRuleUid[segmentCount] = ruleUid;
		segStart[segmentCount] = length;
		segmentCount++;
	}

	public function add(coordId:Int, x:Int, y:Int, srcX:Int, srcY:Int, tid:Int, flips:Int, a:Float) {
		var i = length;
		data[i] = curRuleUid;
		data[i+1] = coordId;
		data[i+2] = tid;
		data[i+3] = flips;
		data[i+4] = x;
		data[i+5] = y;
		data[i+6] = srcX;
		data[i+7] = srcY;
		data[i+8] = Math.round(a*4096);
		length = i + STRIDE;
	}

	public inline function getSegmentRuleUid(seg:Int) return segRuleUid[seg];
	/** First int index of the segment **/
	public inline function getSegmentStart(seg:Int) return segStart[seg];
	/** Int index right after the segment **/
	public inline function getSegmentEnd(seg:Int) return seg+1<segmentCount ? segStart[seg+1] : length;

	// Per tile accessors (tile index, not int index)
	public inline function tileRuleUid(t:Int) return data[t*STRIDE];
	public inline function tileCoordId(t:Int) return data[t*STRIDE+1];
	public inline function tileId(t:Int) return data[t*STRIDE+2];
	public inline function tileFlips(t:Int) return data[t*STRIDE+3];
	public inline function tileX(t:Int) return data[t*STRIDE+4];
	public inline function tileY(t:Int) return data[t*STRIDE+5];
	public inline function tileSrcX(t:Int) return data[t*STRIDE+6];
	public inline function tileSrcY(t:Int) return data[t*STRIDE+7];
	public inline function tileAlpha4096(t:Int) return data[t*STRIDE+8];
}

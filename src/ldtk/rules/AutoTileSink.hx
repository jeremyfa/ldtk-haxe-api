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


/**
	Cell indexed tile store for runtime use, supporting partial recomputes: the tiles of any cell can be cleared and
	rewritten in place (`RuleEngine.computeRect`). Records live in a reusable pool of `STRIDE` ints, chained per cell;
	the capacity is kept between computes and nothing is allocated once the pool has reached its peak size.
	Record layout: ruleIndex (index in the evaluation order), tid, flips, x, y, srcX, srcY, alpha*4096, next record (-1 = end).
**/
class CellTileBuffer implements AutoTileSink {
	public static inline var STRIDE = 9;

	public var records : Array<Int> = [];

	/** Number of cells of the layer (set by `reset`) **/
	public var cellCount(default,null) = 0;

	public var tileCount(default,null) = 0;

	/** Number of rules declared by the last `setRules` **/
	public var rulesCount(default,null) = 0;

	var head : haxe.ds.Vector<Int>;
	var tail : haxe.ds.Vector<Int>;
	var countByRule : haxe.ds.Vector<Int>;
	var ruleIndexByUid : Map<Int,Int> = new Map();
	var freeHead = -1;
	var used = 0;
	var curRuleIndex = 0;

	public function new() {}

	/** Size the store for a layer of `cellCount` cells and empty it **/
	public function reset(cellCount:Int) {
		if( head==null || head.length!=cellCount ) {
			head = new haxe.ds.Vector(cellCount);
			tail = new haxe.ds.Vector(cellCount);
		}
		this.cellCount = cellCount;
		for( i in 0...cellCount ) {
			head[i] = -1;
			tail[i] = -1;
		}
		freeHead = -1;
		used = 0;
		tileCount = 0;
		if( countByRule!=null )
			for( i in 0...countByRule.length )
				countByRule[i] = 0;
	}

	/**
		Declare the rules of the next compute (evaluation order). Must be called before `beginRule`.
		Returns TRUE if the rule list differs from the previous one: the stored rule indexes are then stale
		and the store must be fully recomputed.
	**/
	public function setRules(rulesEvalOrder:Array<RuleDef>) : Bool {
		var changed = rulesCount!=rulesEvalOrder.length;
		if( !changed )
			for( i in 0...rulesEvalOrder.length ) {
				var idx = ruleIndexByUid.get(rulesEvalOrder[i].uid);
				if( idx==null || idx!=i ) {
					changed = true;
					break;
				}
			}
		if( changed ) {
			ruleIndexByUid.clear();
			for( i in 0...rulesEvalOrder.length )
				ruleIndexByUid.set(rulesEvalOrder[i].uid, i);
		}
		if( countByRule==null || countByRule.length<rulesEvalOrder.length ) {
			var old = countByRule;
			countByRule = new haxe.ds.Vector(rulesEvalOrder.length);
			for( i in 0...countByRule.length )
				countByRule[i] = old!=null && i<old.length ? old[i] : 0;
		}
		rulesCount = rulesEvalOrder.length;
		return changed;
	}

	public function beginRule(ruleUid:Int) {
		var idx = ruleIndexByUid.get(ruleUid);
		curRuleIndex = idx==null ? 0 : idx;
	}

	public function add(coordId:Int, x:Int, y:Int, srcX:Int, srcY:Int, tid:Int, flips:Int, a:Float) {
		var i : Int;
		if( freeHead>=0 ) {
			i = freeHead;
			freeHead = records[i+8];
		}
		else {
			i = used;
			used += STRIDE;
		}
		records[i] = curRuleIndex;
		records[i+1] = tid;
		records[i+2] = flips;
		records[i+3] = x;
		records[i+4] = y;
		records[i+5] = srcX;
		records[i+6] = srcY;
		records[i+7] = Math.round(a*4096);
		records[i+8] = -1;

		var t = tail[coordId];
		if( t<0 )
			head[coordId] = i;
		else
			records[t+8] = i;
		tail[coordId] = i;

		countByRule[curRuleIndex]++;
		tileCount++;
	}

	/** Remove the tiles of a cell (the records go back to the free list) **/
	public function clearCell(coordId:Int) {
		var i = head[coordId];
		while( i>=0 ) {
			var next = records[i+8];
			countByRule[ records[i] ]--;
			tileCount--;
			records[i+8] = freeHead;
			freeHead = i;
			i = next;
		}
		head[coordId] = -1;
		tail[coordId] = -1;
	}

	/** Remove the tiles of every cell of a rectangle (inclusive bounds) **/
	public function clearRect(left:Int, top:Int, right:Int, bottom:Int, w:Int) {
		for( cy in top...bottom+1 )
		for( cx in left...right+1 )
			clearCell(cx + cy*w);
	}

	/**
		Write every tile in display order (rules from the last evaluated to the first, cells in ascending order,
		tiles of a cell in production order) as 7 ints per tile: tid, flips, x, y, srcX, srcY, alpha*4096.
		This is the `autoLayerTiles` layout and the exact order produced by `RuleEngine.flatten` in the editor.
		`out` is reused and resized; returns the number of ints written.
	**/
	public function writeDisplayOrder(out:Array<Int>) : Int {
		var n = 0;
		var ri = rulesCount-1;
		while( ri>=0 ) {
			if( countByRule[ri]>0 ) {
				for( cid in 0...cellCount ) {
					var i = head[cid];
					while( i>=0 ) {
						if( records[i]==ri ) {
							out[n] = records[i+1];
							out[n+1] = records[i+2];
							out[n+2] = records[i+3];
							out[n+3] = records[i+4];
							out[n+4] = records[i+5];
							out[n+5] = records[i+6];
							out[n+6] = records[i+7];
							n += 7;
						}
						i = records[i+8];
					}
				}
			}
			ri--;
		}
		if( out.length>n )
			out.resize(n);
		return n;
	}

	/** First record of a cell, or -1 **/
	public inline function cellHead(coordId:Int) return head[coordId];
	/** Record following `i`, or -1 **/
	public inline function recordNext(i:Int) return records[i+8];
}

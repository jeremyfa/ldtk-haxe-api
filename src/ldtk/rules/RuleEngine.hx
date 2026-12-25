package ldtk.rules;

import ldtk.rules.AutoTile;
import ldtk.rules.AutoTileSink;

/**
	The auto-layer rule engine: matches rule patterns against a `RuleSource` IntGrid and produces tiles for a `RuleTarget` layer.
	One engine per target layer instance, reusable. Hot paths never allocate.

	Rules draw with `tileset`, except those that name one of their own (`RuleDef.tileset`).

	Two output paths share the same matching and tile production code:
	- the editor path works on an `AutoTileCache` map (per rule, per cell), supports partial recomputes (`applyRulesInRect`) and applies break-on-match as a final pass;
	- the runtime path writes into a reusable buffer and applies break-on-match on the fly: `computeAll` fills a
	  `FlatTileBuffer`, `computeFull` and `computeRect` fill a `CellTileBuffer` which supports partial recomputes.
	All produce the same tiles.
**/
class RuleEngine {
	public var source : RuleSource;
	public var target : RuleTarget;
	public var tileset : RuleTileset;

	/** Optional: gives the values around the source layer. Without it (default), only `outOfBoundsValue` is used there, as in the LDtk editor. **/
	public var outside : Null<RuleOutside> = null;

	var mapSink : MapAutoTileCache;
	var locks : haxe.ds.Vector<Bool>;

	// Tiles produced by the last `applyRuleAt` (used by the runtime loops to decide break-on-match locks)
	var addedTiles = 0;
	var addedOpaque = false;
	var trackOpaque = false;

	public function new(source:RuleSource, target:RuleTarget, tileset:RuleTileset) {
		this.source = source;
		this.target = target;
		this.tileset = tileset;
		mapSink = new MapAutoTileCache();
	}

	inline function imin(a:Int, b:Int) return a<b ? a : b;
	inline function imax(a:Int, b:Int) return a>b ? a : b;

	function ensureLocks() {
		var n = target.getWidth() * target.getHeight();
		if( locks==null || locks.length!=n )
			locks = new haxe.ds.Vector(n);
		for( i in 0...n )
			locks[i] = false;
	}


	/* MATCHING *****************************************************************/

	/** Does the rule pattern match at given coord? dirX/dirY = -1 test the mirrored pattern. **/
	public function matches(r:RuleDef, cx:Int, cy:Int, dirX=1, dirY=1) : Bool {
		if( r.tileRectsIds.length==0 )
			return false;

		var seed = target.getSeed();
		if( !r.passesChance(seed, cx, cy) )
			return false;

		if( !r.perlinAccepts(seed, cx, cy) )
			return false;

		var size = r.size;
		var radius = Std.int(size/2);
		var w = source.getWidth();
		var h = source.getHeight();
		var pattern = r.pattern;
		var patternAlt = r.patternAlt;

		for( px in 0...size )
		for( py in 0...size ) {
			var id = px + py*size;
			var first = pattern[id];
			if( first==0 )
				continue;

			var scx = cx + dirX*(px-radius);
			var scy = cy + dirY*(py-radius);
			var value : Int;
			if( scx>=0 && scx<w && scy>=0 && scy<h )
				value = source.getIntGrid(scx, scy);
			else {
				value = outside!=null ? outside.getIntGridOutside(scx, scy) : -1;
				if( value<0 ) {
					if( r.outOfBoundsValue==null )
						return false;
					value = r.outOfBoundsValue;
				}
			}

			var alt = patternAlt[id];
			if( alt.length==0 ) {
				// Single condition (fast path)
				if( !termMatches(first, value) )
					return false;
			}
			else {
				// Multiple conditions: (no required value, or any required value matches) AND (no forbidden value matches)
				var hasPositive = false;
				var anyPositiveOk = false;
				for( k in -1...alt.length ) {
					var t = k<0 ? first : alt[k];
					if( t>0 ) {
						hasPositive = true;
						if( !anyPositiveOk && termMatches(t, value) )
							anyPositiveOk = true;
					}
					else if( !termMatches(t, value) )
						return false;
				}
				if( hasPositive && !anyPositiveOk )
					return false;
			}
		}
		return true;
	}

	/** Check a single condition against an IntGrid value: +v = value required, -v = value forbidden, with the "anything" and group special values **/
	inline function termMatches(term:Int, value:Int) : Bool {
		var abs = term<0 ? -term : term;
		if( abs==RuleConst.ANYTHING )
			return term>0 ? value!=0 : value==0;
		else if( abs>=RuleConst.GROUP_VALUE_BASE ) {
			var inGroup = value!=0 && source.getGroupUidOfValue(value)==RuleConst.groupUidFromRuleValue(abs);
			return term>0 ? inGroup : !inGroup;
		}
		else
			return term>0 ? value==abs : value!=abs;
	}


	/* TILE PRODUCTION *****************************************************************/

	/** The tileset a rule draws with: its own when it names one, the one of the engine otherwise **/
	inline function tilesetOf(r:RuleDef) : RuleTileset {
		return r.tileset!=null ? r.tileset : tileset;
	}

	/**
		Check and apply a rule at given coord (all flip variants). Returns TRUE if the rule matched.
		The sink must already be positioned on this rule (`beginRule`).
	**/
	public function applyRuleAt(sink:AutoTileSink, r:RuleDef, cx:Int, cy:Int) : Bool {
		addedTiles = 0;
		addedOpaque = false;

		if( !r.isRelevantAt(source, cx, cy) )
			return false;

		if( !r.passesModulo(cx, cy) )
			return false;

		var matched = false;
		if( matches(r, cx, cy, 1, 1) ) {
			addRuleTilesAt(sink, r, cx, cy, 0);
			matched = true;
		}
		if( ( !matched || !r.breakOnMatch ) && r.flipX && matches(r, cx, cy, -1, 1) ) {
			addRuleTilesAt(sink, r, cx, cy, 1);
			matched = true;
		}
		if( ( !matched || !r.breakOnMatch ) && r.flipY && matches(r, cx, cy, 1, -1) ) {
			addRuleTilesAt(sink, r, cx, cy, 2);
			matched = true;
		}
		if( ( !matched || !r.breakOnMatch ) && r.flipX && r.flipY && matches(r, cx, cy, -1, -1) ) {
			addRuleTilesAt(sink, r, cx, cy, 3);
			matched = true;
		}
		return matched;
	}

	/** Produce the tiles of a matched rule at given coord, for given matching flips (bit0=X, bit1=Y) **/
	public function addRuleTilesAt(sink:AutoTileSink, r:RuleDef, cx:Int, cy:Int, flips:Int) {
		if( target.isCellKilled(cx, cy) )
			return;

		var seed = target.getSeed();
		var tids = r.getRandomTileRectIdsForCoord(seed, cx, cy, flips); // tile pick uses matching flips only
		var renderFlips = flips ^ r.getRandomTileFlipsForCoord(seed, cx, cy, flips); // XOR: a tile matched flipped can be un-flipped by random
		var gridSize = target.getGridSize();
		var baseX = cx*gridSize + r.getXOffsetForCoord(seed, cx, cy, renderFlips);
		var baseY = cy*gridSize + r.getYOffsetForCoord(seed, cx, cy, renderFlips);
		var coordId = cx + cy*target.getWidth();
		var tileset = tilesetOf(r);

		if( r.tileMode==Single ) {
			for( tid in tids )
				emit(sink, tileset, coordId, baseX, baseY, tid, renderFlips, r.alpha);
		}
		else {
			// Stamp: tiles keep their relative layout, around the pivot
			var top = 99999;
			var left = 99999;
			var right = 0;
			var bottom = 0;
			for( tid in tids ) {
				var tcx = tileset.getTileCx(tid);
				var tcy = tileset.getTileCy(tid);
				if( tcy<top ) top = tcy;
				if( tcy>bottom ) bottom = tcy;
				if( tcx<left ) left = tcx;
				if( tcx>right ) right = tcx;
			}
			var sx = (renderFlips & 1)!=0 ? -1 : 1;
			var sy = (renderFlips & 2)!=0 ? -1 : 1;
			var pivotX = target.getTilePivotX();
			var pivotY = target.getTilePivotY();
			for( tid in tids ) {
				var xOff = Std.int( ( tileset.getTileCx(tid) - left - r.pivotX*(right-left) + pivotX ) * gridSize ) * sx;
				var yOff = Std.int( ( tileset.getTileCy(tid) - top - r.pivotY*(bottom-top) + pivotY ) * gridSize ) * sy;
				emit(sink, tileset, coordId, baseX + xOff, baseY + yOff, tid, renderFlips, r.alpha);
			}
		}
	}

	inline function emit(sink:AutoTileSink, tileset:RuleTileset, coordId:Int, x:Int, y:Int, tid:Int, flips:Int, alpha:Float) {
		sink.add(coordId, x, y, tileset.getTileSourceX(tid), tileset.getTileSourceY(tid), tid, flips, alpha);
		addedTiles++;
		if( trackOpaque && !addedOpaque && tileset.isTileOpaque(tid) )
			addedOpaque = true;
	}

	/** TRUE if a rule that produced tiles in a cell prevents the following rules from rendering there **/
	inline function locksCell(r:RuleDef) {
		return r.breakOnMatch || ( !r.hasAnyPositionOffset() && r.alpha>=1 );
	}


	/* RUNTIME PATH *****************************************************************/

	/**
		Compute every tile of the layer into `buffer` (reset first), with break-on-match applied on the fly.
		Tiles are stored rule by rule in evaluation order, cells row by row; iterate the segments backwards to get the display order.
	**/
	public function computeAll(buffer:FlatTileBuffer, rulesEvalOrder:Array<RuleDef>) {
		buffer.reset();
		ensureLocks();
		computeCells(buffer, rulesEvalOrder, 0, 0, target.getWidth()-1, target.getHeight()-1);
	}

	/** Compute every tile of the layer into a cell indexed store (emptied first). Returns the number of computed cells. **/
	public function computeFull(store:CellTileBuffer, rulesEvalOrder:Array<RuleDef>) : Int {
		var w = target.getWidth();
		var h = target.getHeight();
		store.reset(w*h);
		store.setRules(rulesEvalOrder);
		ensureLocks();
		computeCells(store, rulesEvalOrder, 0, 0, w-1, h-1);
		return w*h;
	}

	/**
		Recompute the tiles of a rectangle of cells in a store previously filled by `computeFull` (or `computeRect`),
		after the source IntGrid changed in that rectangle. The area is expanded by `MAX_RADIUS` so that every pattern
		reading a modified cell is re-evaluated; break-on-match locks are reset and recomputed for these cells only.
		The result is identical to a full recompute. Falls back to `computeFull` if the store does not match the layer
		or if the rule list changed. Returns the number of recomputed cells.
	**/
	public function computeRect(store:CellTileBuffer, rulesEvalOrder:Array<RuleDef>, cx:Int, cy:Int, wid:Int, hei:Int) : Int {
		var w = target.getWidth();
		var h = target.getHeight();
		if( store.cellCount!=w*h || locks==null || locks.length!=w*h || store.setRules(rulesEvalOrder) )
			return computeFull(store, rulesEvalOrder);
		if( wid<=0 || hei<=0 )
			return 0;

		var left = imax( 0, cx - RuleConst.MAX_RADIUS );
		var right = imin( w-1, cx + wid-1 + RuleConst.MAX_RADIUS );
		var top = imax( 0, cy - RuleConst.MAX_RADIUS );
		var bottom = imin( h-1, cy + hei-1 + RuleConst.MAX_RADIUS );
		if( right<left || bottom<top )
			return 0;

		store.clearRect(left, top, right, bottom, w);
		for( y in top...bottom+1 )
		for( x in left...right+1 )
			locks[x + y*w] = false;

		computeCells(store, rulesEvalOrder, left, top, right, bottom);
		return (right-left+1) * (bottom-top+1);
	}

	/** Shared runtime loop: rules in evaluation order, cells of the rectangle (inclusive bounds) row by row, locks applied on the fly **/
	function computeCells(sink:AutoTileSink, rulesEvalOrder:Array<RuleDef>, left:Int, top:Int, right:Int, bottom:Int) {
		var w = target.getWidth();

		for( r in rulesEvalOrder ) {
			sink.beginRule(r.uid);
			var mayLock = locksCell(r);
			trackOpaque = mayLock && !r.breakOnMatch;

			for( cy in top...bottom+1 )
			for( cx in left...right+1 ) {
				var cid = cx + cy*w;
				if( locks[cid] )
					continue;

				applyRuleAt(sink, r, cx, cy);
				if( addedTiles>0 && mayLock && ( r.breakOnMatch || addedOpaque ) )
					locks[cid] = true;
			}
		}
		trackOpaque = false;
	}


	/* EDITOR PATH (map cache) *****************************************************************/

	public static function clearRect(cache:AutoTileCache, ruleUid:Int, w:Int, cx:Int, cy:Int, wid:Int, hei:Int) {
		var m = cache.get(ruleUid);
		if( m==null ) {
			cache.set(ruleUid, new Map());
			return;
		}
		for( y in cy...cy+hei )
		for( x in cx...cx+wid )
			m.remove( x + y*w );
	}

	public static function clearRule(cache:AutoTileCache, ruleUid:Int) {
		cache.set(ruleUid, new Map());
	}

	/** Recompute all rules in a rectangle (expanded to cover neighbouring patterns), then apply break-on-match on it **/
	public function applyRulesInRect(cache:AutoTileCache, rulesEvalOrder:Array<RuleDef>, cx:Int, cy:Int, wid:Int, hei:Int) {
		var w = target.getWidth();
		var h = target.getHeight();
		var left = imax( 0, cx - RuleConst.MAX_RADIUS );
		var right = imin( w-1, cx + wid-1 + RuleConst.MAX_RADIUS );
		var top = imax( 0, cy - RuleConst.MAX_RADIUS );
		var bottom = imin( h-1, cy + hei-1 + RuleConst.MAX_RADIUS );

		mapSink.cache = cache;
		for( r in rulesEvalOrder ) {
			clearRect(cache, r.uid, w, left, top, right-left+1, bottom-top+1);
			mapSink.beginRule(r.uid);
			for( x in left...right+1 )
			for( y in top...bottom+1 )
				applyRuleAt(mapSink, r, x, y);
		}

		applyBreakOnMatchesArea(cache, rulesEvalOrder, left, top, right-left+1, bottom-top+1);
	}

	/** Recompute everything into an emptied cache **/
	public function applyAll(cache:AutoTileCache, rulesEvalOrder:Array<RuleDef>) {
		cache.clear();
		applyRulesInRect(cache, rulesEvalOrder, 0, 0, target.getWidth(), target.getHeight());
	}

	/** Recompute a single rule on the whole layer (break-on-match is NOT applied, the caller decides) **/
	public function applyRuleEverywhere(cache:AutoTileCache, r:RuleDef) {
		clearRule(cache, r.uid);
		mapSink.cache = cache;
		mapSink.beginRule(r.uid);

		var w = target.getWidth();
		var h = target.getHeight();
		var area = RuleConst.AREA_SIZE;
		for( ay in 0...Std.int(h/area)+1 )
		for( ax in 0...Std.int(w/area)+1 ) {
			if( !r.isRelevantAt(source, ax*area, ay*area) )
				continue;
			for( cx in ax*area...(ax+1)*area )
			for( cy in ay*area...(ay+1)*area )
				if( cx<w && cy<h )
					applyRuleAt(mapSink, r, cx, cy);
		}
	}

	/** Discard the tiles hidden by break-on-match rules (or opaque tiles) in given area **/
	public function applyBreakOnMatchesArea(cache:AutoTileCache, rulesEvalOrder:Array<RuleDef>, cx:Int, cy:Int, wid:Int, hei:Int) {
		var w = target.getWidth();
		var h = target.getHeight();
		var left = imax(0, cx);
		var top = imax(0, cy);
		var right = imin(w-1, left + wid-1);
		var bottom = imin(h-1, top + hei-1);

		ensureLocks();

		for( y in top...bottom+1 )
		for( x in left...right+1 ) {
			var cid = x + y*w;
			for( r in rulesEvalOrder ) {
				var m = cache.get(r.uid);
				if( m==null )
					continue;
				var tiles = m.get(cid);
				if( tiles==null )
					continue;

				if( locks[cid] )
					m.remove(cid); // tiles below locks are discarded
				else if( r.breakOnMatch )
					locks[cid] = true;
				else if( !r.hasAnyPositionOffset() && r.alpha>=1 ) {
					var tileset = tilesetOf(r);
					for( t in tiles )
						if( tileset.isTileOpaque(t.tid) ) {
							locks[cid] = true;
							break;
						}
				}
			}
		}
	}

	/** Tiles of the cache in a deterministic order: rules in display order, cells by ascending coordId **/
	public static function flatten(cache:AutoTileCache, rulesDisplayOrder:Array<RuleDef>) : Array<FlatAutoTile> {
		var out : Array<FlatAutoTile> = [];
		for( r in rulesDisplayOrder ) {
			var m = cache.get(r.uid);
			if( m==null )
				continue;
			var keys = [ for(k in m.keys()) k ];
			keys.sort( (a,b)->a-b );
			for( k in keys )
				for( t in m.get(k) )
					out.push({ ruleUid:r.uid, coordId:k, tile:t });
		}
		return out;
	}

	/** Convert flattened tiles to the `autoLayerTiles` JSON format **/
	public static function toJsonTiles(flat:Array<FlatAutoTile>) : Array<ldtk.Json.Tile> {
		return [ for(f in flat) {
			px: [ f.tile.x, f.tile.y ],
			src: [ f.tile.srcX, f.tile.srcY ],
			f: f.tile.flips,
			t: f.tile.tid,
			d: [ f.ruleUid, f.coordId ],
			a: f.tile.a,
		} ];
	}
}

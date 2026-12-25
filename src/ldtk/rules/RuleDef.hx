package ldtk.rules;

import ldtk.Json.AutoLayerRuleTileMode;
import ldtk.Json.AutoLayerRuleCheckerMode;

/**
	All the data of an auto-layer rule needed to compute tiles, plus the pure pattern helpers.
	The LDtk editor extends this class; other consumers (games, tools) build instances with `fromJson`.
	Pattern cell encoding: see `RuleConst`.
**/
class RuleDef {
	static var EMPTY_TILE_IDS : Array<Int> = [];

	public var uid : Int;
	public var size(default,null) : Int;

	/** First condition of each cell (0 = ignored). Row major, `cx + cy*size`. **/
	public var pattern : Array<Int> = [];

	/** Extra conditions of each cell. Invariant: patternAlt[i].length>0 implies pattern[i]!=0 **/
	public var patternAlt : Array<Array<Int>> = [];

	public var tileRectsIds : Array<Array<Int>> = [];
	public var chance : Float = 1.0;
	public var breakOnMatch = true;
	public var alpha = 1.;
	public var outOfBoundsValue : Null<Int>;
	public var flipX = false;
	public var flipY = false;
	public var tileRandomFlipX = false;
	public var tileRandomFlipY = false;
	public var active = true;
	public var tileMode : AutoLayerRuleTileMode = Single;
	public var checker : AutoLayerRuleCheckerMode = None;
	public var pivotX = 0.;
	public var pivotY = 0.;
	public var xModulo = 1;
	public var yModulo = 1;
	public var xOffset = 0;
	public var yOffset = 0;
	public var tileXOffset = 0;
	public var tileYOffset = 0;
	public var tileRandomXMin = 0;
	public var tileRandomXMax = 0;
	public var tileRandomYMin = 0;
	public var tileRandomYMax = 0;
	public var perlinActive = false;
	public var perlinSeed : Int = 0;
	public var perlinScale : Float = 0.2;
	public var perlinOctaves = 2;

	/** Optional: the tileset this rule draws with. Without it (default), the one of the engine. **/
	public var tileset : Null<RuleTileset> = null;

	/** IntGrid values (or group rule values) that must exist for this rule to possibly match. Derived by `updateUsedValues()`. **/
	public var explicitlyRequiredValues(default,null) : Array<Int> = [];

	var _perlin : Null<RulePerlin>;

	public var radius(get,never) : Int;
	inline function get_radius() return size<=1 ? 1 : Std.int(size*0.5);


	public function new(uid:Int, size=3) {
		if( !RuleConst.isValidPatternSize(size) )
			throw 'Invalid rule size ${size}x$size';

		this.uid = uid;
		this.size = size;
		perlinSeed = uid;
		initPattern();
	}


	/* PATTERN *****************************************************************/

	inline function coordId(cx:Int, cy:Int) return cx + cy*size;

	public inline function isValidCoord(cx:Int, cy:Int) {
		return cx>=0 && cx<size && cy>=0 && cy<size;
	}

	function initPattern() {
		pattern = [];
		patternAlt = [];
		for(i in 0...size*size) {
			pattern[i] = 0;
			patternAlt[i] = [];
		}
		updateUsedValues();
	}

	/** Recompute `explicitlyRequiredValues`. Must be called after any pattern change. Only single-condition cells are hard requirements. **/
	public function updateUsedValues() {
		explicitlyRequiredValues = [];
		for(i in 0...pattern.length) {
			if( patternAlt[i]!=null && patternAlt[i].length>0 )
				continue;
			var v = pattern[i];
			if( v>0 && v!=RuleConst.ANYTHING && explicitlyRequiredValues.indexOf(v)<0 )
				explicitlyRequiredValues.push(v);
		}
	}

	public inline function getPattern(cx:Int, cy:Int) : Int {
		return pattern[ coordId(cx,cy) ];
	}

	/** Set a cell to a single condition (any extra condition of this cell is discarded) **/
	public inline function setPattern(cx:Int, cy:Int, v:Int) : Int {
		if( !isValidCoord(cx,cy) )
			return 0;
		pattern[ coordId(cx,cy) ] = v;
		patternAlt[ coordId(cx,cy) ] = [];
		return v;
	}

	/** All the conditions of a cell (first one from `pattern`, then the extra ones), or an empty array. Allocates: not for hot paths. **/
	public function getCellConditions(cx:Int, cy:Int) : Array<Int> {
		if( !isValidCoord(cx,cy) || pattern[coordId(cx,cy)]==0 )
			return [];
		return [ pattern[coordId(cx,cy)] ].concat( patternAlt[coordId(cx,cy)] );
	}

	public inline function hasMultiConditions(cx:Int, cy:Int) {
		return isValidCoord(cx,cy) && patternAlt[coordId(cx,cy)].length>0;
	}

	public function hasAnyMultiConditionCell() {
		for(alt in patternAlt)
			if( alt.length>0 )
				return true;
		return false;
	}

	/**
		Replace all the conditions of a cell. Zeros are removed, duplicates are removed, and if both +v and -v are present only the last one is kept.
		A cell matches if (it has no required value, or the cell value is one of the required values) AND (the cell value is none of the forbidden values).
	**/
	public function setCellConditions(cx:Int, cy:Int, conds:Array<Int>) {
		if( !isValidCoord(cx,cy) )
			return;

		var normalized : Array<Int> = [];
		for(v in conds) {
			if( v==0 )
				continue;
			normalized.remove(v);
			normalized.remove(-v);
			normalized.push(v);
		}

		var i = coordId(cx,cy);
		pattern[i] = normalized.length==0 ? 0 : normalized[0];
		patternAlt[i] = normalized.length<=1 ? [] : normalized.slice(1);
		updateUsedValues();
	}

	public function fill(v:Int) {
		for(cx in 0...size)
		for(cy in 0...size)
			setPattern(cx,cy,v);
		updateUsedValues();
	}

	/** Change the pattern size, keeping the existing cells centered **/
	public function resize(newSize:Int) {
		if( !RuleConst.isValidPatternSize(newSize) )
			throw 'Invalid rule size ${newSize}x$newSize';

		var oldSize = size;
		var oldPatt = pattern;
		var oldAlt = patternAlt;
		var pad = Std.int( (newSize>oldSize ? newSize-oldSize : oldSize-newSize) / 2 );

		size = newSize;
		initPattern();
		if( newSize<oldSize ) {
			for( cx in 0...newSize )
			for( cy in 0...newSize ) {
				pattern[cx + cy*newSize] = oldPatt[cx+pad + (cy+pad)*oldSize];
				patternAlt[cx + cy*newSize] = oldAlt[cx+pad + (cy+pad)*oldSize];
			}
		}
		else {
			for( cx in 0...oldSize )
			for( cy in 0...oldSize ) {
				pattern[cx+pad + (cy+pad)*newSize] = oldPatt[cx + cy*oldSize];
				patternAlt[cx+pad + (cy+pad)*newSize] = oldAlt[cx + cy*oldSize];
			}
		}
		updateUsedValues();
	}

	/** Shrink the pattern while its borders are empty **/
	public function trim() {
		while( size>1 ) {
			var emptyBorder = true;
			for( cx in 0...size )
				if( pattern[coordId(cx,0)]!=0 || pattern[coordId(cx,size-1)]!=0 ) {
					emptyBorder = false;
					break;
				}
			if( emptyBorder )
				for( cy in 0...size )
					if( pattern[coordId(0,cy)]!=0 || pattern[coordId(size-1,cy)]!=0 ) {
						emptyBorder = false;
						break;
					}
			if( emptyBorder )
				resize(size-2);
			else
				break;
		}
	}

	public function isEmpty() {
		for(v in pattern)
			if( v!=0 )
				return false;
		return tileRectsIds.length==0;
	}

	public function isSymetricX() {
		for( cx in 0...Std.int(size*0.5) )
		for( cy in 0...size )
			if( !cellEquals( coordId(cx,cy), coordId(size-1-cx,cy) ) )
				return false;
		return true;
	}

	public function isSymetricY() {
		for( cx in 0...size )
		for( cy in 0...Std.int(size*0.5) )
			if( !cellEquals( coordId(cx,cy), coordId(cx,size-1-cy) ) )
				return false;
		return true;
	}

	/** Compare all the conditions of 2 cells (order insensitive) **/
	function cellEquals(i:Int, j:Int) : Bool {
		if( pattern[i]==0 || pattern[j]==0 )
			return pattern[i]==pattern[j];

		var a = [ pattern[i] ].concat( patternAlt[i] );
		var b = [ pattern[j] ].concat( patternAlt[j] );
		if( a.length!=b.length )
			return false;

		a.sort( (x,y)->x-y );
		b.sort( (x,y)->x-y );
		for(k in 0...a.length)
			if( a[k]!=b[k] )
				return false;
		return true;
	}


	/* FLAGS *****************************************************************/

	public inline function hasAnyPositionOffset() {
		return tileRandomXMin!=0 || tileRandomXMax!=0 || tileRandomYMin!=0 || tileRandomYMax!=0 || tileXOffset!=0 || tileYOffset!=0;
	}

	public inline function hasRandomTileFlip() {
		return tileRandomFlipX || tileRandomFlipY;
	}

	/** Any random variation of the rendered tile (position offset or flip). For UI purpose. **/
	public inline function hasAnyRandomVariation() {
		return hasAnyPositionOffset() || hasRandomTileFlip();
	}

	/** TRUE if this rule uses any random feature (chance, perlin, tile pick, offsets, flips) **/
	public function hasAnyRandomFeature() {
		return chance<1 || perlinActive || tileRectsIds.length>1
			|| tileRandomXMin!=0 || tileRandomXMax!=0 || tileRandomYMin!=0 || tileRandomYMax!=0
			|| tileRandomFlipX || tileRandomFlipY;
	}

	public inline function hasPerlin() return perlinActive;

	public function setPerlin(active:Bool) {
		perlinActive = active;
		if( !active )
			_perlin = null;
	}

	public function getPerlin() : RulePerlin {
		if( _perlin==null )
			_perlin = RulePerlin.forRules();
		return _perlin;
	}


	/* MATCHING HELPERS (no allocation) *****************************************************************/

	/** Random chance test, shared by the 4 flip variants of a cell **/
	public inline function passesChance(layerSeed:Int, cx:Int, cy:Int) : Bool {
		return chance>0 && ( chance>=1 || RuleRandom.randSeedCoords(layerSeed+uid, cx, cy, 100) < chance*100 );
	}

	/** Perlin filtering test **/
	public inline function perlinAccepts(layerSeed:Int, cx:Int, cy:Int) : Bool {
		return !perlinActive || getPerlin().perlin(layerSeed+perlinSeed, cx*perlinScale, cy*perlinScale, perlinOctaves) >= 0;
	}

	/** Modulo and checker tests **/
	public function passesModulo(cx:Int, cy:Int) : Bool {
		if( checker!=Vertical && (cy-yOffset) % yModulo!=0 )
			return false;
		if( checker==Vertical && ( cy + ( Std.int(cx/xModulo)%2 ) )%yModulo!=0 )
			return false;
		if( checker!=Horizontal && (cx-xOffset) % xModulo!=0 )
			return false;
		if( checker==Horizontal && ( cx + ( Std.int(cy/yModulo)%2 ) )%xModulo!=0 )
			return false;
		return true;
	}

	/** Prefilter: FALSE if a required value is absent from the whole source layer **/
	public function isRelevantIn(source:RuleSource) : Bool {
		for(v in explicitlyRequiredValues)
			if( !source.containsIntGridValueOrGroup(v) )
				return false;
		return true;
	}

	/** Prefilter: FALSE if a required value is absent from the areas covered by the pattern around given coord **/
	public function isRelevantAt(source:RuleSource, cx:Int, cy:Int) : Bool {
		for(v in explicitlyRequiredValues) {
			if( !source.containsIntGridValueOrGroup(v) )
				return false;
			else if( size==1 && !source.hasIntGridValueInArea(v,cx,cy) )
				return false;
			else if( size>1
				&& !source.hasIntGridValueInArea(v,cx-radius,cy-radius)
				&& !source.hasIntGridValueInArea(v,cx+radius,cy-radius)
				&& !source.hasIntGridValueInArea(v,cx+radius,cy+radius)
				&& !source.hasIntGridValueInArea(v,cx-radius,cy+radius) )
					return false;
		}
		return true;
	}

	/** The tile rect to render at given coord (a reference into `tileRectsIds`, do not modify) **/
	public function getRandomTileRectIdsForCoord(seed:Int, cx:Int, cy:Int, flips:Int) : Array<Int> {
		if( tileRectsIds.length==0 )
			return EMPTY_TILE_IDS;
		else
			return tileRectsIds[ RuleRandom.randSeedCoords( uid+seed+flips, cx, cy, tileRectsIds.length ) ];
	}

	/** Random render flip bits (bit0=X, bit1=Y) for given coord, based on tileRandomFlipX/Y **/
	public function getRandomTileFlipsForCoord(seed:Int, cx:Int, cy:Int, flips:Int) : Int {
		var out = 0;
		if( tileRandomFlipX && RuleRandom.randSeedCoords( uid+seed+flips+7919, cx, cy, 100 ) < 50 )
			out |= 1;
		if( tileRandomFlipY && RuleRandom.randSeedCoords( uid+seed+flips+104729, cx, cy, 100 ) < 50 )
			out |= 2;
		return out;
	}

	public function getXOffsetForCoord(seed:Int, cx:Int, cy:Int, flips:Int) : Int {
		return ( (flips & 1)!=0 ? -1 : 1 ) * ( tileXOffset + (
			tileRandomXMin==0 && tileRandomXMax==0
				? 0
				: RuleRandom.randSeedCoords( uid+seed+flips, cx, cy, tileRandomXMax-tileRandomXMin+1 ) + tileRandomXMin
		));
	}

	public function getYOffsetForCoord(seed:Int, cx:Int, cy:Int, flips:Int) : Int {
		return ( (flips & 2)!=0 ? -1 : 1 ) * ( tileYOffset + (
			tileRandomYMin==0 && tileRandomYMax==0
				? 0
				: RuleRandom.randSeedCoords( uid+seed+1, cx, cy, tileRandomYMax-tileRandomYMin+1 ) + tileRandomYMin
		));
	}


	/* JSON *****************************************************************/

	static inline function readInt(v:Dynamic, def:Int) : Int {
		return v==null ? def : Std.int(v);
	}

	static inline function readFloat(v:Dynamic, def:Float) : Float {
		return v==null ? def : (v:Float);
	}

	static inline function readBool(v:Dynamic, def:Bool) : Bool {
		return v==null ? def : (v==true);
	}

	public static function readTileMode(v:Dynamic) : AutoLayerRuleTileMode {
		return switch Std.string(v) {
			case "Stamp": Stamp;
			case _: Single;
		}
	}

	public static function readCheckerMode(v:Dynamic) : AutoLayerRuleCheckerMode {
		return switch Std.string(v) {
			case "Horizontal": Horizontal;
			case "Vertical": Vertical;
			case _: None;
		}
	}

	public static function fromJson(json:ldtk.Json.AutoRuleDef) : RuleDef {
		var j : Dynamic = json;
		var r = new RuleDef( readInt(j.uid, 0), readInt(j.size, 3) );
		readJsonInto(r, json);
		return r;
	}

	/** Read every field from JSON into an existing rule (tolerant to missing fields and legacy formats) **/
	public static function readJsonInto(r:RuleDef, json:ldtk.Json.AutoRuleDef) {
		var j : Dynamic = json; // dynamic access: fields may be missing, and typed Int/Bool fields can't be null on static targets
		r.tileMode = readTileMode(j.tileMode);

		// Tiles (legacy `tileIds` support)
		r.tileRectsIds = [];
		var rects : Array<Dynamic> = j.tileRectsIds;
		if( rects!=null ) {
			for( rect in rects )
				r.tileRectsIds.push( [ for( t in (rect:Array<Dynamic>) ) Std.int(t) ] );
		}
		else if( j.tileIds!=null ) {
			var ids = [ for( t in (j.tileIds : Array<Dynamic>) ) Std.int(t) ];
			switch r.tileMode {
				case Single: for( t in ids ) r.tileRectsIds.push([t]);
				case Stamp: r.tileRectsIds.push(ids);
			}
		}

		// Pattern
		var cells = r.size*r.size;
		var jsonPattern : Array<Dynamic> = j.pattern;
		for( i in 0...cells )
			r.pattern[i] = jsonPattern!=null && i<jsonPattern.length && jsonPattern[i]!=null ? Std.int(jsonPattern[i]) : 0;

		var jsonAlt : Array<Dynamic> = j.patternAlt;
		var validAlt = jsonAlt!=null && jsonAlt.length==cells;
		for( i in 0...cells ) {
			var extra : Array<Int> = [];
			if( validAlt && Std.isOfType(jsonAlt[i], Array) )
				for( v in (cast jsonAlt[i] : Array<Dynamic>) )
					if( v!=null && Std.int(v)!=0 )
						extra.push( Std.int(v) );
			if( r.pattern[i]==0 && extra.length>0 )
				r.pattern[i] = extra.shift();
			r.patternAlt[i] = extra;
		}

		r.active = readBool(j.active, true);
		r.breakOnMatch = readBool(j.breakOnMatch, false); // default to FALSE to avoid breaking old maps
		r.chance = readFloat(j.chance, 1);
		r.alpha = readFloat(j.alpha, 1);
		r.outOfBoundsValue = j.outOfBoundsValue==null ? null : Std.int(j.outOfBoundsValue);
		r.flipX = readBool(j.flipX, false);
		r.flipY = readBool(j.flipY, false);
		r.tileRandomFlipX = readBool(j.tileRandomFlipX, false);
		r.tileRandomFlipY = readBool(j.tileRandomFlipY, false);
		r.checker = readCheckerMode(j.checker);
		r.pivotX = readFloat(j.pivotX, 0);
		r.pivotY = readFloat(j.pivotY, 0);
		r.xModulo = readInt(j.xModulo, 1);
		r.yModulo = readInt(j.yModulo, 1);
		r.xOffset = readInt(j.xOffset, 0);
		r.yOffset = readInt(j.yOffset, 0);
		r.tileXOffset = readInt(j.tileXOffset, 0);
		r.tileYOffset = readInt(j.tileYOffset, 0);
		r.tileRandomXMin = readInt(j.tileRandomXMin, 0);
		r.tileRandomXMax = readInt(j.tileRandomXMax, 0);
		r.tileRandomYMin = readInt(j.tileRandomYMin, 0);
		r.tileRandomYMax = readInt(j.tileRandomYMax, 0);
		if( r.tileRandomXMin>r.tileRandomXMax ) r.tileRandomXMax = r.tileRandomXMin;
		if( r.tileRandomYMin>r.tileRandomYMax ) r.tileRandomYMax = r.tileRandomYMin;
		if( r.xModulo<1 ) r.xModulo = 1;
		if( r.yModulo<1 ) r.yModulo = 1;

		r.perlinActive = readBool(j.perlinActive, false);
		r.perlinScale = readFloat(j.perlinScale, 0.2);
		r.perlinOctaves = readInt(j.perlinOctaves, 2);
		r.perlinSeed = readInt(j.perlinSeed, r.uid);
		r._perlin = null;

		r.updateUsedValues();
	}
}

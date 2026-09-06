package ldtk.rules;

/** Tileset geometry and opacity needed by the rule engine **/
interface RuleTileset {
	function getTileCx(tileId:Int) : Int;
	function getTileCy(tileId:Int) : Int;
	function getTileSourceX(tileId:Int) : Int;
	function getTileSourceY(tileId:Int) : Int;
	function isTileOpaque(tileId:Int) : Bool;
}

/**
	Tileset geometry computed from plain numbers, as found in the project JSON.
	`opaqueTiles` is the `cachedPixelData.opaqueTiles` string: one char per tile id, "1" = fully opaque.
**/
class SimpleRuleTileset implements RuleTileset {
	public var cWid(default,null) : Int;
	public var cHei(default,null) : Int;
	public var tileGridSize(default,null) : Int;
	public var padding(default,null) : Int;
	public var spacing(default,null) : Int;
	var opaque : Null<haxe.ds.Vector<Bool>>;

	public function new(cWid:Int, cHei:Int, tileGridSize:Int, padding:Int, spacing:Int, ?opaqueTiles:String) {
		this.cWid = cWid;
		this.cHei = cHei;
		this.tileGridSize = tileGridSize;
		this.padding = padding;
		this.spacing = spacing;
		setOpaqueTiles(opaqueTiles);
	}

	public static function computeCWid(pxWid:Int, tileGridSize:Int, padding:Int, spacing:Int) : Int {
		return Math.ceil( (pxWid - padding*2) / (tileGridSize + spacing) );
	}

	public static function fromJson(json:ldtk.Json.TilesetDefJson) : SimpleRuleTileset {
		var j : Dynamic = json; // dynamic access: typed Int fields can't be null on static targets
		var padding = j.padding==null ? 0 : Std.int(j.padding);
		var spacing = j.spacing==null ? 0 : Std.int(j.spacing);
		var tileGridSize = Std.int(j.tileGridSize);
		return new SimpleRuleTileset(
			computeCWid(Std.int(j.pxWid), tileGridSize, padding, spacing),
			computeCWid(Std.int(j.pxHei), tileGridSize, padding, spacing),
			tileGridSize,
			padding,
			spacing,
			j.cachedPixelData==null || j.cachedPixelData.opaqueTiles==null ? null : Std.string(j.cachedPixelData.opaqueTiles)
		);
	}

	public function setOpaqueTiles(?opaqueTiles:String) {
		if( opaqueTiles==null || opaqueTiles.length!=cWid*cHei )
			opaque = null;
		else {
			opaque = new haxe.ds.Vector(opaqueTiles.length);
			var one = "1".code;
			for( i in 0...opaqueTiles.length )
				opaque[i] = opaqueTiles.charCodeAt(i)==one;
		}
	}

	public inline function getTileCx(tileId:Int) return tileId - cWid * Std.int(tileId / cWid);
	public inline function getTileCy(tileId:Int) return Std.int(tileId / cWid);
	public inline function getTileSourceX(tileId:Int) return padding + getTileCx(tileId) * (tileGridSize + spacing);
	public inline function getTileSourceY(tileId:Int) return padding + getTileCy(tileId) * (tileGridSize + spacing);

	public inline function isTileOpaque(tileId:Int) {
		return opaque!=null && tileId>=0 && tileId<opaque.length && opaque[tileId];
	}
}

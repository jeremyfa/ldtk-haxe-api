import haxe.Int32;
import ldtk.rules.RuleRandom;
import ldtk.rules.RulePerlin;
import ldtk.rules.RuleDef;
import ldtk.rules.RuleLayerDef;
import ldtk.rules.RuleEngine;
import ldtk.rules.RuleSource;
import ldtk.rules.RuleTarget;
import ldtk.rules.ArrayRuleSource;
import ldtk.rules.RuleTileset;
import ldtk.rules.AutoTileSink;
import ldtk.rules.AutoTile;

/**
	Cross target determinism test of the `ldtk.rules` engine.
	Usage: RulesDeterminismTest <fixturesDir> [outputFile] [--bench N]
	Prints one stable line per check; the outputs of every target must be identical.
	Floats are never printed directly: they are scaled and rounded to integers first.
**/
@:buildXml('<files id="haxe"><compilerflag value="-ffp-contract=off"/></files>')
class RulesDeterminismTest {
	static var out : StringBuf;
	static var failures = 0;
	static var benchIterations = 0;

	static function line(s:String) {
		out.add(s);
		out.add("\n");
	}

	static function fail(s:String) {
		failures++;
		line("FAIL "+s);
	}

	static function main() {
		var args = Sys.args();
		var fixturesDir = "tests/rules/fixtures";
		var outputFile : Null<String> = null;
		var compareAll : Null<String> = null;
		var i = 0;
		while( i<args.length ) {
			switch args[i] {
				case "--bench": benchIterations = Std.parseInt(args[i+1]); i++;
				case "--compare-all": compareAll = args[i+1]; i++;
				case a: if( fixturesDir=="tests/rules/fixtures" && i==0 ) fixturesDir = a; else outputFile = a;
			}
			i++;
		}
		out = new StringBuf();

		// Standalone mode: compare every layer of a project saved by the editor against the engine (all rules, random ones included)
		if( compareAll!=null ) {
			var json : ldtk.Json.ProjectJson = haxe.Json.parse( sys.io.File.getContent(compareAll) );
			var project = new FixtureProject(json);
			for( level in project.allLevels() )
			for( li in project.layerInstances(level) ) {
				var run = project.makeRun(level, li);
				if( run!=null )
					runLayer(compareAll, level.identifier, run, true, true);
			}
			line( failures==0 ? "RESULT ok" : 'RESULT $failures failure(s)' );
			Sys.print(out.toString());
			Sys.exit( failures==0 ? 0 : 1 );
		}

		testRandom();
		testPerlin();
		testFixtures(fixturesDir);

		line( failures==0 ? "RESULT ok" : 'RESULT $failures failure(s)' );

		var str = out.toString();
		Sys.print(str);
		if( outputFile!=null )
			sys.io.File.saveContent(outputFile, str);
		Sys.exit( failures==0 ? 0 : 1 );
	}


	/* PRIMITIVES *****************************************************************/

	static function testRandom() {
		for( seed in [0, 1, 12345, 9999999, -7] )
		for( x in [0, 1, 7, 100, 4095] )
		for( y in [0, 3, 50, 777] )
		for( max in [1, 2, 4, 100, 9999999] )
			line('rand $seed $x $y $max = ${RuleRandom.randSeedCoords(seed, x, y, max)}');

		var outOfRange = 0;
		for( i in 0...100000 ) {
			var max = 1 + (i % 13);
			var v = RuleRandom.randSeedCoords( i*7919, i % 97, i % 89, max );
			if( v<0 || v>=max )
				outOfRange++;
		}
		if( outOfRange>0 )
			fail('randSeedCoords out of range: $outOfRange');
		line('rand outOfRange = $outOfRange');
		line('rand max<=0 = ${RuleRandom.randSeedCoords(42, 3, 4, 0)} ${RuleRandom.randSeedCoords(42, 3, 4, -5)}');
		line('deriveLayerSeed = ${RuleRandom.deriveLayerSeed(123456, 42)} ${RuleRandom.deriveLayerSeed(9999999, 1717171717)}');
	}

	static function testPerlin() {
		var p = RulePerlin.forRules();
		for( seed in [0, 1, 424242, 109999998] )
		for( xi in [0, 2, 17, 333, 1499] )
		for( yi in [0, 6, 124, 800] )
		for( octaves in [1, 2, 4] ) {
			var v = p.perlin(seed, xi*0.1, yi*0.1, octaves);
			line('perlin $seed $xi $yi $octaves = ${Math.round(v*1e9)}');
		}
	}


	/* FIXTURES *****************************************************************/

	static function testFixtures(dir:String) {
		if( !sys.FileSystem.exists(dir) ) {
			line('fixtures: directory not found ($dir)');
			return;
		}
		var files = sys.FileSystem.readDirectory(dir);
		files.sort( (a,b)->a<b ? -1 : a>b ? 1 : 0 );
		var any = false;
		for( f in files ) {
			if( !StringTools.endsWith(f, ".ldtk") )
				continue;
			any = true;
			testProject(f, dir+"/"+f);
		}
		if( !any )
			line("fixtures: none");
	}

	static function testProject(name:String, path:String) {
		var json : ldtk.Json.ProjectJson = haxe.Json.parse( sys.io.File.getContent(path) );
		var project = new FixtureProject(json);

		var levels = project.allLevels();
		line('project $name levels=${levels.length} layerDefs=${project.layerDefs.length}');

		var biggest : Null<LayerRun> = null;
		for( level in levels )
		for( li in project.layerInstances(level) ) {
			var run = project.makeRun(level, li);
			if( run==null )
				continue;
			runLayer(name, level.identifier, run, true);
			if( biggest==null || run.target.getWidth()*run.target.getHeight() > biggest.target.getWidth()*biggest.target.getHeight() )
				biggest = run;
		}

		// Random feature variants: force random features on every rule, hash only
		for( variant in ["randflip", "randoffset", "chance", "perlin", "all"] ) {
			var vproject = new FixtureProject(json);
			for( ld in vproject.layerDefs )
			for( g in ld.groups )
			for( r in g.rules ) {
				if( variant=="randflip" || variant=="all" ) { r.tileRandomFlipX = true; r.tileRandomFlipY = true; }
				if( variant=="randoffset" || variant=="all" ) { r.tileRandomXMin = -3; r.tileRandomXMax = 3; r.tileRandomYMin = -2; r.tileRandomYMax = 2; }
				if( variant=="chance" || variant=="all" ) r.chance = 0.5;
				if( variant=="perlin" || variant=="all" ) r.setPerlin(true);
			}
			var h : Int32 = FNV_INIT;
			var tiles = 0;
			for( level in vproject.allLevels() )
			for( li in vproject.layerInstances(level) ) {
				var run = vproject.makeRun(level, li);
				if( run==null )
					continue;
				var buf = new FlatTileBuffer();
				run.engine.computeAll(buf, run.rulesEval);
				h = hashBuffer(buf, h);
				tiles += buf.tileCount;
			}
			line('variant $name $variant tiles=$tiles hash=${(h:Int)}');
		}

		// Benchmark (stderr only, so it doesn't affect the compared output)
		if( benchIterations>0 && biggest!=null ) {
			var buf = new FlatTileBuffer();
			biggest.engine.computeAll(buf, biggest.rulesEval); // warm up, allocates the buffer once
			var t0 = haxe.Timer.stamp();
			for( i in 0...benchIterations )
				biggest.engine.computeAll(buf, biggest.rulesEval);
			var dt = (haxe.Timer.stamp()-t0) / benchIterations;
			Sys.stderr().writeString('bench $name ${biggest.target.getWidth()}x${biggest.target.getHeight()} cells, ${biggest.rulesEval.length} rules, ${buf.tileCount} tiles: ${Math.round(dt*1000000)/1000} ms per full pass\n');

			// Partial recompute of a 3x3 brush at the center, toggling a cell value each time
			var store = new CellTileBuffer();
			biggest.engine.computeFull(store, biggest.rulesEval);
			var out : Array<Int> = [];
			var cx = Std.int(biggest.source.cWid/2);
			var cy = Std.int(biggest.source.cHei/2);
			var cells = 0;
			t0 = haxe.Timer.stamp();
			for( i in 0...benchIterations ) {
				biggest.source.setIntGrid(cx, cy, i%2==0 ? 1 : 0);
				cells += biggest.engine.computeRect(store, biggest.rulesEval, cx-1, cy-1, 3, 3);
				store.writeDisplayOrder(out);
			}
			dt = (haxe.Timer.stamp()-t0) / benchIterations;
			Sys.stderr().writeString('bench $name partial 3x3 (${Std.int(cells/benchIterations)} cells recomputed, output written): ${Math.round(dt*1000000)/1000} ms per pass\n');
		}
	}

	static function runLayer(project:String, levelId:String, run:LayerRun, checkBaked:Bool, allRules=false) {
		// Runtime path
		var buf = new FlatTileBuffer();
		run.engine.computeAll(buf, run.rulesEval);

		// Editor path
		var cache : AutoTileCache = new Map();
		run.engine.applyAll(cache, run.rulesEval);
		var flat = RuleEngine.flatten(cache, run.rulesDisplay);

		// Both paths must produce the same tiles in the same order
		var flatFromBuffer = bufferToFlat(buf);
		var same = flat.length==flatFromBuffer.length;
		if( same )
			for( i in 0...flat.length )
				if( !sameTile(flat[i], flatFromBuffer[i]) ) {
					same = false;
					break;
				}
		if( !same )
			fail('$project $levelId ${run.identifier}: runtime path (${flatFromBuffer.length} tiles) differs from editor path (${flat.length} tiles)');

		// Cell indexed store (runtime path with partial recompute support) must match the flat buffer, int for int
		var store = new CellTileBuffer();
		run.engine.computeFull(store, run.rulesEval);
		var fromStore : Array<Int> = [];
		store.writeDisplayOrder(fromStore);
		if( !sameInts(fromStore, bufferToStride7(buf)) )
			fail('$project $levelId ${run.identifier}: cell store (${store.tileCount} tiles) differs from flat buffer (${buf.tileCount} tiles)');

		// Compare with the tiles baked in the fixture, rule by rule, for the deterministic prefix of the evaluation order
		// (a rule is only comparable if no random feature exists in itself nor in any rule evaluated before it,
		// since earlier rules may lock cells through break-on-match)
		var baked = "skipped";
		if( checkBaked && run.bakedTiles!=null ) {
			var computed = new Map<String,Int>();
			for( f in flatFromBuffer )
				incr(computed, '${f.ruleUid}|${f.coordId}|${f.tile.tid}|${f.tile.flips}|${f.tile.x}|${f.tile.y}');
			var expected = new Map<String,Int>();
			for( t in run.bakedTiles ) {
				var tDyn : Dynamic = t;
				incr(expected, '${Std.int(tDyn.d[0])}|${Std.int(tDyn.d[1])}|${Std.int(tDyn.t)}|${Std.int(tDyn.f)}|${Std.int(tDyn.px[0])}|${Std.int(tDyn.px[1])}');
			}

			var checkedRules = 0;
			var missing = 0;
			var extra = 0;
			for( r in run.rulesEval ) {
				if( !allRules && r.hasAnyRandomFeature() )
					break;
				checkedRules++;
				var prefix = '${r.uid}|';
				for( k in expected.keys() )
					if( StringTools.startsWith(k, prefix) && ( !computed.exists(k) || computed.get(k)<expected.get(k) ) )
						missing++;
				for( k in computed.keys() )
					if( StringTools.startsWith(k, prefix) && ( !expected.exists(k) || expected.get(k)<computed.get(k) ) )
						extra++;
			}
			baked = missing==0 && extra==0 ? 'identical(${checkedRules}/${run.rulesEval.length} rules)' : 'missing=$missing extra=$extra (${checkedRules}/${run.rulesEval.length} rules)';
			if( missing>0 || extra>0 )
				fail('$project $levelId ${run.identifier}: computed tiles differ from baked tiles ($baked)');
		}

		var h = hashBuffer(buf, FNV_INIT);
		line('layer $project $levelId ${run.identifier} rules=${run.rulesEval.length} tiles=${buf.tileCount} hash=${(h:Int)} baked=$baked');

		if( !allRules )
			testIncremental(project, levelId, run);
	}

	/**
		Partial recompute: apply deterministic pseudo random edits to a copy of the source IntGrid, recompute only the
		edited rectangle in one store and everything in a control store, and require identical outputs after each edit.
		The incremental source is maintained with `recountRect` (the runtime situation: the array is modified directly),
		the control source with a full `recount`.
	**/
	static function testIncremental(project:String, levelId:String, run:LayerRun) {
		var w = run.source.cWid;
		var h = run.source.cHei;
		var grid = run.source.intGrid.copy();
		var srcInc = new ArrayRuleSource(grid, w, h, run.sourceGroupUids);
		var srcCtrl = new ArrayRuleSource(grid, w, h, run.sourceGroupUids);
		var engineInc = new RuleEngine(srcInc, run.target, run.engine.tileset);
		var engineCtrl = new RuleEngine(srcCtrl, run.target, run.engine.tileset);

		var maxValue = 1;
		for( v in grid )
			if( v>maxValue )
				maxValue = v;

		var storeInc = new CellTileBuffer();
		var storeCtrl = new CellTileBuffer();
		engineInc.computeFull(storeInc, run.rulesEval);
		var outInc : Array<Int> = [];
		var outCtrl : Array<Int> = [];

		var seed = run.rulesEval.length * 7919 + w * 31 + h;
		var totalCells = 0;
		var edits = 40;
		var mismatches = 0;
		for( k in 0...edits ) {
			var kind = RuleRandom.randSeedCoords(seed, k, 0, 6);
			var value = RuleRandom.randSeedCoords(seed, k, 1, maxValue+1);
			var x = RuleRandom.randSeedCoords(seed, k, 2, w);
			var y = RuleRandom.randSeedCoords(seed, k, 3, h);
			var rx = x, ry = y, rw = 1, rh = 1;
			switch kind {
				case 0, 1: // single cell
				case 2: rx = x-1; ry = y-1; rw = 3; rh = 3; // brush
				case 3: rw = 12; // horizontal line
				case 4: rx = (k%2==0) ? 0 : w-4; ry = (k%4<2) ? 0 : h-4; rw = 4; rh = 4; // block on a border
				case _: value = grid[x + y*w]; // no-op edit
			}
			for( cy in ry...ry+rh )
			for( cx in rx...rx+rw )
				if( cx>=0 && cy>=0 && cx<w && cy<h )
					grid[cx + cy*w] = value;

			srcInc.recountRect(rx, ry, rw, rh);
			totalCells += engineInc.computeRect(storeInc, run.rulesEval, rx, ry, rw, rh);
			srcCtrl.recount();
			engineCtrl.computeFull(storeCtrl, run.rulesEval);

			storeInc.writeDisplayOrder(outInc);
			storeCtrl.writeDisplayOrder(outCtrl);
			if( !sameInts(outInc, outCtrl) ) {
				mismatches++;
				if( mismatches==1 )
					fail('$project $levelId ${run.identifier}: partial recompute differs from full recompute at edit $k (kind=$kind value=$value rect=$rx,$ry ${rw}x$rh, ${storeInc.tileCount} vs ${storeCtrl.tileCount} tiles)');
			}
		}

		// The incrementally maintained prefilter counters must equal freshly recounted ones
		var values = new Map<Int,Bool>();
		for( v in grid )
			if( v!=0 ) {
				values.set(v, true);
				var g = srcCtrl.getGroupUidOfValue(v);
				if( g>=0 )
					values.set( ldtk.rules.RuleConst.ruleValueFromGroupUid(g), true );
			}
		var counterErrors = 0;
		for( v in values.keys() ) {
			if( srcInc.containsIntGridValueOrGroup(v)!=srcCtrl.containsIntGridValueOrGroup(v) )
				counterErrors++;
			for( cy in 0...h )
			for( cx in 0...w )
				if( srcInc.hasIntGridValueInArea(v, cx, cy)!=srcCtrl.hasIntGridValueInArea(v, cx, cy) )
					counterErrors++;
		}
		if( counterErrors>0 )
			fail('$project $levelId ${run.identifier}: recountRect counters differ from recount ($counterErrors)');

		var hh = hashInts(outInc, FNV_INIT);
		line('incremental $project $levelId ${run.identifier} edits=$edits cells=$totalCells tiles=${storeInc.tileCount} hash=${(hh:Int)} mismatches=$mismatches');
	}

	static function sameInts(a:Array<Int>, b:Array<Int>) : Bool {
		if( a.length!=b.length )
			return false;
		for( i in 0...a.length )
			if( a[i]!=b[i] )
				return false;
		return true;
	}

	/** Buffer tiles in display order (segments backwards) as 7 ints per tile: the `autoLayerTiles` layout **/
	static function bufferToStride7(buf:FlatTileBuffer) : Array<Int> {
		var out = [];
		var seg = buf.segmentCount-1;
		while( seg>=0 ) {
			var i = buf.getSegmentStart(seg);
			var end = buf.getSegmentEnd(seg);
			while( i<end ) {
				for( k in 2...9 )
					out.push(buf.data[i+k]);
				i += FlatTileBuffer.STRIDE;
			}
			seg--;
		}
		return out;
	}

	static function hashInts(a:Array<Int>, h:Int32) : Int32 {
		for( v in a )
			h = ( h ^ (v:Int32) ) * FNV_PRIME;
		return h;
	}

	static inline function incr(m:Map<String,Int>, k:String) {
		m.set(k, m.exists(k) ? m.get(k)+1 : 1);
	}

	static function sameTile(a:FlatAutoTile, b:FlatAutoTile) {
		return a.ruleUid==b.ruleUid && a.coordId==b.coordId && a.tile.tid==b.tile.tid && a.tile.flips==b.tile.flips
			&& a.tile.x==b.tile.x && a.tile.y==b.tile.y && a.tile.srcX==b.tile.srcX && a.tile.srcY==b.tile.srcY
			&& Math.round(a.tile.a*4096)==Math.round(b.tile.a*4096);
	}

	/** Buffer tiles in display order (segments backwards) **/
	static function bufferToFlat(buf:FlatTileBuffer) : Array<FlatAutoTile> {
		var out = [];
		var seg = buf.segmentCount-1;
		while( seg>=0 ) {
			var i = buf.getSegmentStart(seg);
			var end = buf.getSegmentEnd(seg);
			while( i<end ) {
				var t = Std.int(i / FlatTileBuffer.STRIDE);
				out.push({
					ruleUid: buf.tileRuleUid(t),
					coordId: buf.tileCoordId(t),
					tile: { tid: buf.tileId(t), flips: buf.tileFlips(t), x: buf.tileX(t), y: buf.tileY(t), srcX: buf.tileSrcX(t), srcY: buf.tileSrcY(t), a: buf.tileAlpha4096(t)/4096 },
				});
				i += FlatTileBuffer.STRIDE;
			}
			seg--;
		}
		return out;
	}

	static inline var FNV_INIT : Int32 = -2128831035; // 0x811C9DC5
	static inline var FNV_PRIME : Int32 = 16777619;

	static function hashBuffer(buf:FlatTileBuffer, h:Int32) : Int32 {
		var seg = buf.segmentCount-1;
		while( seg>=0 ) {
			var i = buf.getSegmentStart(seg);
			var end = buf.getSegmentEnd(seg);
			while( i<end ) {
				h = ( h ^ (buf.data[i]:Int32) ) * FNV_PRIME;
				i++;
			}
			seg--;
		}
		return h;
	}
}


/** One auto-layer instance ready to be computed **/
class LayerRun {
	public var identifier : String;
	public var engine : RuleEngine;
	public var target : FixtureTarget;
	public var rulesEval : Array<RuleDef>;
	public var rulesDisplay : Array<RuleDef>;
	public var bakedTiles : Null<Array<ldtk.Json.Tile>>;
	public var source : ArrayRuleSource;
	public var sourceGroupUids : haxe.ds.Vector<Int>;
	public function new() {}
}


class FixtureTarget implements RuleTarget {
	public var seed : Int;
	public var gridSize : Int;
	public var tilePivotX : Float;
	public var tilePivotY : Float;
	public var width : Int;
	public var height : Int;
	public var killerW = 0;
	public var killerH = 0;
	public var killed : Null<haxe.ds.Vector<Bool>>;

	public function new() {}
	public function getSeed() return seed;
	public function getGridSize() return gridSize;
	public function getTilePivotX() return tilePivotX;
	public function getTilePivotY() return tilePivotY;
	public function getWidth() return width;
	public function getHeight() return height;
	public function isCellKilled(cx:Int, cy:Int) {
		return killed!=null && cx>=0 && cy>=0 && cx<killerW && cy<killerH && killed[cx + cy*killerW];
	}
}


/** Minimal project reader for the fixtures **/
class FixtureProject {
	public var json : ldtk.Json.ProjectJson;
	public var layerDefs : Array<RuleLayerDef> = [];
	var layerDefsByUid : Map<Int,RuleLayerDef> = new Map();
	var tilesetsByUid : Map<Int,ldtk.Json.TilesetDefJson> = new Map();

	public function new(json:ldtk.Json.ProjectJson) {
		this.json = json;
		for( ldJson in json.defs.layers ) {
			var ld = RuleLayerDef.fromJson(ldJson);
			layerDefs.push(ld);
			layerDefsByUid.set(ld.uid, ld);
		}
		for( td in json.defs.tilesets ) {
			var tdDyn : Dynamic = td;
			tilesetsByUid.set( Std.int(tdDyn.uid), td );
		}
	}

	public function allLevels() : Array<ldtk.Json.LevelJson> {
		var all = [];
		if( json.levels!=null )
			for( l in json.levels )
				all.push(l);
		if( json.worlds!=null )
			for( w in json.worlds )
				if( w.levels!=null )
					for( l in w.levels )
						all.push(l);
		return all;
	}

	public function layerInstances(level:ldtk.Json.LevelJson) : Array<ldtk.Json.LayerInstanceJson> {
		return level.layerInstances==null ? [] : level.layerInstances;
	}

	function findLayerInstance(level:ldtk.Json.LevelJson, layerDefUid:Int) : Null<ldtk.Json.LayerInstanceJson> {
		for( li in layerInstances(level) )
			if( Std.int(li.layerDefUid)==layerDefUid )
				return li;
		return null;
	}

	public function makeRun(level:ldtk.Json.LevelJson, li:ldtk.Json.LayerInstanceJson) : Null<LayerRun> {
		var liDyn : Dynamic = li;
		var def = layerDefsByUid.get( Std.int(li.layerDefUid) );
		if( def==null || !def.rulesCanBeUsed() )
			return null;

		// Source IntGrid
		var sourceLi = def.isAutoLayer ? findLayerInstance(level, def.autoSourceLayerDefUid) : li;
		if( sourceLi==null || sourceLi.intGridCsv==null )
			return null;
		var sourceDef = layerDefsByUid.get( Std.int(sourceLi.layerDefUid) );
		var csv = [ for(v in (cast sourceLi.intGridCsv : Array<Dynamic>)) Std.int(v) ];
		var source = new ArrayRuleSource(csv, Std.int(sourceLi.__cWid), Std.int(sourceLi.__cHei), sourceDef.valueGroupUids);

		// Tileset
		var tdUid = liDyn.__tilesetDefUid!=null ? Std.int(liDyn.__tilesetDefUid) : def.tilesetDefUid;
		var tdJson = tilesetsByUid.get(tdUid);
		if( tdJson==null )
			return null;
		var tileset = SimpleRuleTileset.fromJson(tdJson);

		// Target
		var target = new FixtureTarget();
		target.seed = liDyn.seed==null ? 0 : Std.int(liDyn.seed);
		target.gridSize = def.gridSize;
		target.tilePivotX = def.tilePivotX;
		target.tilePivotY = def.tilePivotY;
		target.width = Std.int(li.__cWid);
		target.height = Std.int(li.__cHei);
		if( def.autoTilesKilledByOtherLayerUid!=null ) {
			var killer = findLayerInstance(level, def.autoTilesKilledByOtherLayerUid);
			if( killer!=null && killer.gridTiles!=null ) {
				target.killerW = Std.int(killer.__cWid);
				target.killerH = Std.int(killer.__cHei);
				target.killed = new haxe.ds.Vector(target.killerW*target.killerH);
				for( i in 0...target.killed.length )
					target.killed[i] = false;
				for( t in killer.gridTiles ) {
					var tDyn : Dynamic = t;
					var cid = Std.int(tDyn.d[0]);
					if( cid>=0 && cid<target.killed.length )
						target.killed[cid] = true;
				}
			}
		}

		// Biome values
		var biomeValues : Null<Array<String>> = null;
		if( def.biomeFieldUid!=null && level.fieldInstances!=null )
			for( fi in level.fieldInstances )
				if( Std.int((fi:Dynamic).defUid)==def.biomeFieldUid ) {
					var v : Dynamic = (fi:Dynamic).__value;
					if( v==null )
						biomeValues = null;
					else if( Std.isOfType(v, Array) )
						biomeValues = [ for(s in (v:Array<Dynamic>)) s==null ? null : Std.string(s) ];
					else
						biomeValues = [ Std.string(v) ];
				}

		// Optional rules
		var optionalRules = new Map<Int,Bool>();
		if( li.optionalRules!=null )
			for( uid in li.optionalRules )
				optionalRules.set( Std.int(uid), true );

		var run = new LayerRun();
		run.identifier = li.__identifier;
		run.target = target;
		run.engine = new RuleEngine(source, target, tileset);
		run.source = source;
		run.sourceGroupUids = sourceDef.valueGroupUids;
		run.rulesEval = def.rulesInEvalOrder(biomeValues, optionalRules);
		run.rulesDisplay = def.rulesInDisplayOrder(biomeValues, optionalRules);
		run.bakedTiles = li.autoLayerTiles;
		return run;
	}
}

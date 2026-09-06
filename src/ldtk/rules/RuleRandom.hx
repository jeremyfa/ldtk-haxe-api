package ldtk.rules;

import haxe.Int32;

/**
	Deterministic, target independent random helpers for the rule engine.
	All arithmetic is done in 32 bits (`haxe.Int32`) so that JS, C++, C# and every other target produce the same values.
**/
class RuleRandom {
	/**
		Seeded random for a x/y coord. Result range: [0, max) for max>0, always 0 for max<=0.
	**/
	public static function randSeedCoords(seed:Int, x:Int, y:Int, max:Int) : Int {
		if( max<=0 )
			return 0;

		var h : Int32 = (seed:Int32) + (x:Int32) * (374761393:Int32) + (y:Int32) * (668265263:Int32); // all constants are prime
		h = ( h ^ (h >> 13) ) * (1274126177:Int32);
		h = h ^ (h >> 16); // arithmetic shift: bit 31 is xored with itself, so h>=0
		return ( h % (max:Int32) : Int );
	}

	/** Derive a per-layer random seed from a level root seed **/
	public static inline function deriveLayerSeed(rootSeed:Int, layerDefUid:Int) : Int {
		return randSeedCoords(rootSeed, layerDefUid, 0, 9999999);
	}
}

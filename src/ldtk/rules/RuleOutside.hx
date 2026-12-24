package ldtk.rules;

/**
	What is around the IntGrid layer a rule pattern is matched against: the layer of a neighbouring level, most often.
	Optional (see `RuleEngine.outside`). The LDtk editor does not have it: a pattern that goes out of the layer
	only gets the `outOfBoundsValue` of its rule there.
**/
interface RuleOutside {
	/**
		IntGrid value at given coord, which is out of the bounds of the source layer (0 = empty).
		Returns -1 when nothing is known there: the `outOfBoundsValue` of the rule is then used, as without this.
	**/
	function getIntGridOutside(cx:Int, cy:Int) : Int;
}

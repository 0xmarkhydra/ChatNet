// PostgreSQL translate() folds Vietnamese diacritics without requiring the unaccent extension.
// Keep positions aligned: each rune in From maps to the matching rune in To.
package searchx

const From = "àáảãạăằắẳẵặâầấẩẫậÀÁẢÃẠĂẰẮẲẴẶÂẦẤẨẪẬèéẻẽẹêềếểễệÈÉẺẼẸÊỀẾỂỄỆìíỉĩịÌÍỈĨỊòóỏõọôồốổỗộơờớởỡợÒÓỎÕỌÔỒỐỔỖỘƠỜỚỞỠỢùúủũụưừứửữựÙÚỦŨỤƯỪỨỬỮỰỳýỷỹỵỲÝỶỸỴđĐ"
const To = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaeeeeeeeeeeeeeeeeeeeeeeiiiiiiiiiioooooooooooooooooooooooooooooooooouuuuuuuuuuuuuuuuuuuuuuyyyyyyyyyydd"

// Accented Vietnamese letters are normalized in SQL with translate(lower(value), From, To).
func FoldSQL(value string) string {
	return "translate(lower(" + value + "), '" + From + "', '" + To + "')"
}

// LiteralFoldPatternCTEs computes a folded needle and its literal accent-equivalent
// regex. parameter is a trusted SQL parameter expression, never user text.
// Each class contains one-rune equivalents; metacharacters are escaped.
func LiteralFoldPatternCTEs(parameter string) string {
	return `search_term AS MATERIALIZED (SELECT ` + FoldSQL(parameter) + ` AS folded), search_classes AS MATERIALIZED (
 SELECT substr('` + To + `',i,1) AS target,string_agg(substr('` + From + `',i,1),'' ORDER BY i) AS variants
 FROM generate_series(1,char_length('` + From + `')) g(i) GROUP BY 1
 ), search_pattern AS MATERIALIZED (
 SELECT COALESCE(string_agg(CASE WHEN c.variants IS NOT NULL THEN '['||substr(t.folded,i,1)||c.variants||']'
 WHEN strpos('.*+?()[]{}^$|'||chr(92),substr(t.folded,i,1))>0 THEN chr(92)||substr(t.folded,i,1)
 ELSE substr(t.folded,i,1) END,'' ORDER BY i),'') AS pattern
 FROM search_term t CROSS JOIN LATERAL generate_series(1,char_length(t.folded)) g(i)
 LEFT JOIN search_classes c ON c.target=substr(t.folded,i,1)
 )`
}

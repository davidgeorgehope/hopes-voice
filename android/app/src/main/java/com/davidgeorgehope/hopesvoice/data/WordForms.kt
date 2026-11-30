package com.davidgeorgehope.hopesvoice.data

/**
 * Grammar forms for a word, offered on long-press: plurals for things, tenses
 * for actions, comparatives for describing words, and the other cases of a
 * pronoun. Rules plus a small irregular list; the base word comes first.
 */
object WordForms {
    fun forms(word: String, wordClass: WordClass? = null): List<String> {
        val base = word.trim()
        val lower = base.lowercase()
        if (lower.isEmpty() || lower.contains(" ")) return listOf(base)
        val cls = wordClass ?: WordClass.guess(lower)
        val out = when {
            PRONOUNS.containsKey(lower) -> PRONOUNS.getValue(lower).toMutableList()
            cls == WordClass.NOUN -> mutableListOf(lower, plural(lower))
            cls == WordClass.VERB -> verbForms(lower).toMutableList()
            cls == WordClass.ADJECTIVE -> adjectiveForms(lower).toMutableList()
            else -> mutableListOf(lower)
        }
        if (out.isNotEmpty()) out[0] = base
        return unique(out)
    }

    fun plural(word: String): String {
        IRREGULAR_PLURALS[word]?.let { return it }
        if (word.endsWith("y")) {
            val before = word.dropLast(1).lastOrNull()
            if (before != null && before !in VOWELS) return word.dropLast(1) + "ies"
        }
        if (listOf("s", "x", "z", "ch", "sh").any { word.endsWith(it) }) return word + "es"
        return word + "s"
    }

    fun verbForms(verb: String): List<String> {
        val third = THIRD_PERSON_IRREGULAR[verb] ?: sForm(verb)
        val ing = ING_IRREGULAR[verb] ?: ingForm(verb)
        val irregular = IRREGULAR_VERBS[verb]
        return if (irregular != null) {
            listOf(verb, third, ing, irregular.first, irregular.second)
        } else {
            listOf(verb, third, ing, edForm(verb))
        }
    }

    fun adjectiveForms(adjective: String): List<String> {
        IRREGULAR_ADJECTIVES[adjective]?.let { return listOf(adjective, it.first, it.second) }
        if (adjective.length > 6) return listOf(adjective)
        if (adjective.endsWith("e")) return listOf(adjective, adjective + "r", adjective + "st")
        if (adjective.endsWith("y")) {
            val before = adjective.dropLast(1).lastOrNull()
            if (before != null && before !in VOWELS) {
                val stem = adjective.dropLast(1)
                return listOf(adjective, stem + "ier", stem + "iest")
            }
        }
        if (doublesFinalConsonant(adjective)) {
            val doubled = adjective + adjective.last()
            return listOf(adjective, doubled + "er", doubled + "est")
        }
        return listOf(adjective, adjective + "er", adjective + "est")
    }

    enum class VerbLevel {
        NOW, DID, WILL, MORE,
        ;

        val title: String
            get() = when (this) {
                NOW -> "Now"
                DID -> "Now and did"
                WILL -> "Now, did, and will"
                MORE -> "All forms"
            }

        fun encode(): String = when (this) {
            NOW -> "now"
            DID -> "did"
            WILL -> "will"
            MORE -> "more"
        }

        companion object {
            fun decode(raw: String?): VerbLevel = when (raw?.trim()?.lowercase()) {
                "now" -> NOW
                "did" -> DID
                "will" -> WILL
                else -> MORE
            }
        }
    }

    data class Kinds(
        val nouns: Boolean = true,
        val verbs: Boolean = true,
        val pronouns: Boolean = true,
        val adjectives: Boolean = true,
    ) {
        fun includes(wordClass: WordClass, isPronoun: Boolean): Boolean {
            if (isPronoun) return pronouns
            return when (wordClass) {
                WordClass.NOUN -> nouns
                WordClass.VERB -> verbs
                WordClass.ADJECTIVE -> adjectives
                else -> true
            }
        }

        companion object {
            val ALL = Kinds()
        }
    }

    data class Row(
        val id: String,
        val title: String?,
        val forms: List<String>,
    )

    fun isPronoun(word: String): Boolean =
        PRONOUNS.containsKey(word.trim().lowercase())

    fun agreeingPresent(verb: String, pronoun: String): String {
        val lower = verb.lowercase()
        val person = pronoun.trim().lowercase()
        val third = setOf("he", "him", "his", "she", "her", "hers", "it", "its")
        val forms = verbForms(lower)
        return if (person in third && forms.size > 1) forms[1] else forms[0]
    }

    fun visibleForms(
        word: String,
        wordClass: WordClass? = null,
        kinds: Kinds = Kinds.ALL,
        verbLevel: VerbLevel = VerbLevel.MORE,
    ): List<String> = layout(word, wordClass, kinds, verbLevel).flatMap { it.forms }

    fun layout(
        word: String,
        wordClass: WordClass? = null,
        kinds: Kinds = Kinds.ALL,
        verbLevel: VerbLevel = VerbLevel.MORE,
        agreeingPronoun: String? = null,
    ): List<Row> {
        val base = word.trim()
        val lower = base.lowercase()
        if (lower.isEmpty() || lower.contains(" ")) {
            return listOf(Row(id = "forms", title = null, forms = listOf(base)))
        }
        val isPronounWord = PRONOUNS.containsKey(lower)
        val cls = wordClass ?: WordClass.guess(lower)
        if (!kinds.includes(cls, isPronounWord)) {
            return listOf(Row(id = "forms", title = null, forms = listOf(base)))
        }
        if (isPronounWord) {
            return listOf(Row(id = "forms", title = null, forms = forms(word, cls)))
        }
        if (cls == WordClass.VERB) {
            return verbRows(base, lower, verbLevel, agreeingPronoun)
        }
        return listOf(Row(id = "forms", title = null, forms = forms(word, cls)))
    }

    private fun verbRows(base: String, lower: String, level: VerbLevel, agreeingPronoun: String?): List<Row> {
        val all = verbForms(lower)
        var now = if (all.size > 1) all.take(3).toMutableList() else all.toMutableList()
        if (now.isNotEmpty()) now[0] = base
        if (agreeingPronoun != null) {
            val match = agreeingPresent(verb = lower, pronoun = agreeingPronoun)
            now = (listOf(match) + now.filter { it.lowercase() != match.lowercase() }).toMutableList()
        }
        val past = if (all.size > 3) listOf(all[3]) else emptyList()
        val future = listOf("will $base")
        val extra = if (all.size > 4) all.drop(4) else emptyList()
        val rows = mutableListOf(Row(id = "now", title = "Now", forms = unique(now)))
        if (level != VerbLevel.NOW && past.isNotEmpty()) {
            rows += Row(id = "before", title = "Before", forms = unique(past))
        }
        if (level == VerbLevel.WILL || level == VerbLevel.MORE) {
            rows += Row(id = "later", title = "Later", forms = future)
        }
        if (level == VerbLevel.MORE && extra.isNotEmpty()) {
            rows += Row(id = "more", title = "More", forms = unique(extra))
        }
        return rows.filter { it.forms.isNotEmpty() }
    }

    private fun sForm(verb: String): String {
        if (verb.endsWith("y")) {
            val before = verb.dropLast(1).lastOrNull()
            if (before != null && before !in VOWELS) return verb.dropLast(1) + "ies"
        }
        if (listOf("s", "x", "z", "ch", "sh", "o").any { verb.endsWith(it) }) return verb + "es"
        return verb + "s"
    }

    private fun doublesFinalConsonant(word: String): Boolean {
        if (word.length < 3 || word.length > 4) return false
        val chars = word.toCharArray()
        val last = chars[chars.size - 1]
        val mid = chars[chars.size - 2]
        val first = chars[chars.size - 3]
        return last !in VOWELS && last !in "wxy" && mid in VOWELS && first !in VOWELS
    }

    private fun ingForm(verb: String): String {
        if (verb.endsWith("ie")) return verb.dropLast(2) + "ying"
        if (verb.endsWith("e") && !verb.endsWith("ee") && verb.length > 2) return verb.dropLast(1) + "ing"
        if (doublesFinalConsonant(verb)) return verb + verb.last() + "ing"
        return verb + "ing"
    }

    private fun edForm(verb: String): String {
        if (verb.endsWith("e")) return verb + "d"
        if (verb.endsWith("y")) {
            val before = verb.dropLast(1).lastOrNull()
            if (before != null && before !in VOWELS) return verb.dropLast(1) + "ied"
        }
        if (doublesFinalConsonant(verb)) return verb + verb.last() + "ed"
        return verb + "ed"
    }

    private fun unique(forms: List<String>): List<String> {
        val seen = mutableSetOf<String>()
        return forms.filter { seen.add(it.lowercase()) }
    }

    private const val VOWELS = "aeiou"

    private val IRREGULAR_PLURALS = mapOf(
        "child" to "children", "man" to "men", "woman" to "women", "person" to "people",
        "mouse" to "mice", "foot" to "feet", "tooth" to "teeth", "goose" to "geese",
        "sheep" to "sheep", "fish" to "fish", "deer" to "deer", "leaf" to "leaves",
        "knife" to "knives", "wolf" to "wolves", "shelf" to "shelves", "potato" to "potatoes",
        "tomato" to "tomatoes", "baby" to "babies", "puppy" to "puppies", "ox" to "oxen",
    )

    private val IRREGULAR_VERBS = mapOf(
        "be" to ("was" to "been"), "go" to ("went" to "gone"), "eat" to ("ate" to "eaten"),
        "drink" to ("drank" to "drunk"), "see" to ("saw" to "seen"), "come" to ("came" to "come"),
        "get" to ("got" to "got"), "give" to ("gave" to "given"), "have" to ("had" to "had"),
        "do" to ("did" to "done"), "make" to ("made" to "made"), "take" to ("took" to "taken"),
        "run" to ("ran" to "run"), "sit" to ("sat" to "sat"), "sleep" to ("slept" to "slept"),
        "read" to ("read" to "read"), "say" to ("said" to "said"), "tell" to ("told" to "told"),
        "find" to ("found" to "found"), "feel" to ("felt" to "felt"), "fall" to ("fell" to "fallen"),
        "hold" to ("held" to "held"), "swim" to ("swam" to "swum"), "sing" to ("sang" to "sung"),
        "ride" to ("rode" to "ridden"), "write" to ("wrote" to "written"), "draw" to ("drew" to "drawn"),
        "throw" to ("threw" to "thrown"), "break" to ("broke" to "broken"), "buy" to ("bought" to "bought"),
        "bring" to ("brought" to "brought"), "think" to ("thought" to "thought"), "know" to ("knew" to "known"),
        "put" to ("put" to "put"), "cut" to ("cut" to "cut"), "hurt" to ("hurt" to "hurt"),
        "stand" to ("stood" to "stood"), "wear" to ("wore" to "worn"), "win" to ("won" to "won"),
        "hide" to ("hid" to "hidden"), "blow" to ("blew" to "blown"), "build" to ("built" to "built"),
        "catch" to ("caught" to "caught"), "fly" to ("flew" to "flown"), "begin" to ("began" to "begun"),
        "lose" to ("lost" to "lost"), "meet" to ("met" to "met"), "pay" to ("paid" to "paid"),
        "send" to ("sent" to "sent"), "spend" to ("spent" to "spent"), "teach" to ("taught" to "taught"),
        "wake" to ("woke" to "woken"), "forget" to ("forgot" to "forgotten"), "shake" to ("shook" to "shaken"),
    )

    private val THIRD_PERSON_IRREGULAR = mapOf("be" to "is", "have" to "has", "do" to "does", "go" to "goes")
    private val ING_IRREGULAR = mapOf("be" to "being", "see" to "seeing", "lie" to "lying", "die" to "dying", "tie" to "tying")

    private val IRREGULAR_ADJECTIVES = mapOf(
        "good" to ("better" to "best"), "bad" to ("worse" to "worst"), "far" to ("farther" to "farthest"),
        "little" to ("littler" to "littlest"), "many" to ("more" to "most"), "much" to ("more" to "most"),
    )

    private val PRONOUNS: Map<String, List<String>> = buildMap {
        val sets = listOf(
            listOf("I", "me", "my", "mine", "myself"),
            listOf("you", "your", "yours", "yourself"),
            listOf("he", "him", "his", "himself"),
            listOf("she", "her", "hers", "herself"),
            listOf("it", "its", "itself"),
            listOf("we", "us", "our", "ours", "ourselves"),
            listOf("they", "them", "their", "theirs", "themselves"),
        )
        for (set in sets) {
            for (word in set) {
                put(word.lowercase(), listOf(word) + set.filter { it != word })
            }
        }
    }
}

extension PromiseLanguage {
    static let english = PromiseLanguage(
        writesSpaces: true, comma: ", ",
        subjects: ["i'll", "i will", "i'm going to", "i am going to", "i'm gonna", "i shall", "let me", "will"],
        joiners: ["and", "but", "so", "then", "and then"],
        leadIns: [
            "ok", "okay", "sure", "yes", "yeah", "yep", "yup", "great", "thanks", "thank you", "alright", "all right", "right",
            "no problem",
            "of course", "sorry", "hi", "hey", "hello", "and", "but", "so", "then", "well", "got it", "no worries", "sounds good", "cool",
        ],
        modals: [
            "definitely", "certainly", "surely", "also", "then", "just", "quickly", "gladly", "happily", "personally", "be sure to",
            "make sure to", "go ahead and", "try and", "still",
        ],
        preludes: ["first", "carefully", "properly", "finally"],
        deeds: [
            "send", "resend", "forward", "share", "email", "e-mail", "mail", "message", "text", "dm", "ping", "call", "phone", "ring",
            "reply", "respond", "answer", "write", "write up", "write back", "get back to", "get back with", "get this", "get that",
            "get it",
            "get them", "get you", "come back to you", "circle back", "follow up", "touch base", "reach out", "let you know",
            "let him know", "let her know", "let them know", "tell you", "tell him", "tell her", "tell them", "give you", "give him",
            "give her",
            "give them", "give it", "ask", "confirm", "check", "double check", "double-check", "look at", "look into", "look over",
            "take a look", "take care of", "handle", "deal with", "sort", "sort out", "fix", "finish", "complete", "wrap up", "prepare",
            "draft", "update", "revise", "review", "proofread", "edit", "translate", "submit", "deliver", "drop off", "drop it", "bring",
            "pick up", "pick you up", "pick it up", "pick him up", "pick her up", "pick them up", "book", "reserve", "schedule", "set up",
            "arrange", "organize", "order", "pay", "transfer", "refund", "reimburse", "post", "upload", "publish", "print", "sign", "scan",
            "return the", "return your", "return it", "do", "do it", "do that", "do this", "do the", "have it", "have that", "have this",
            "have them", "show you", "walk you through", "merge", "deploy", "push", "test", "work on", "put together", "remind",
            "introduce",
        ],
        states: [
            "do nothing", "do well", "do fine", "do better", "do my best", "call it", "call in sick", "check in", "check out", "answer to",
            "get it all", "get this over", "get it over", "get back to work", "get back to normal", "get back to school",
            "get back to town",
            "get back to the office", "have it all", "have that day", "have this day", "test positive", "test my", "ring in", "write off",
            "order in",
            "complete my degree", "finish work", "finish school", "finish early", "finish late", "sort of", "text and", "sign off",
            "sign out",
        ],
        negations: [
            "not", "never", "cannot", "can't", "won't", "don't", "doesn't", "didn't", "isn't", "wasn't", "wouldn't", "couldn't",
            "shouldn't",
            "haven't", "hasn't", "hadn't", "ain't", "aren't", "nothing", "nobody", "no longer", "cant", "wont",
        ],
        questions: ["or not", "shall i", "should i"],
        reports: [
            "said", "says", "say", "saying", "told", "tells", "asked", "asks", "wrote", "writes", "replied", "replies", "claimed", "claims",
            "promised", "promises", "thinks", "thought", "quote", "quoted", "mentioned", "heard", "wish", "hope", "maybe", "perhaps",
        ],
        past: ["yesterday", "already", "last week", "last night", "last month", "last year", "ago", "earlier today"],
        conditions: ["if", "unless", "in case", "assuming", "provided", "providing", "whether", "suppose", "supposing", "as long as"],
        closingParticles: [],
        partsOfNoun: [
            "the", "a", "an", "my", "your", "our", "his", "her", "their", "its", "for", "of", "from", "about", "until", "till", "since",
            "than", "last", "every", "each",
        ])
}

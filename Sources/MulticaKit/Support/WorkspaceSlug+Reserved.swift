import Foundation

// Generated from the server's reserved workspace slugs
// (multica-ai/multica, server/internal/handler/reserved_slugs.json).
// The server is the authority and rejects these with 400; checking here
// lets the create form say so before submitting.

extension WorkspaceSlug {
    static let reserved: Set<String> = [
        ".well-known", "_next", "aa", "ab", "about", "abuse", "account", "admin", "ae", "af", "agents", "ak", "am",
        "an", "api", "apps", "ar", "as", "assets", "auth", "autopilots", "av", "ay", "az", "ba", "be", "bg", "bi",
        "billing", "blog", "bm", "bn", "bo", "br", "bs", "ca", "callback", "careers", "cdn", "ce", "ch", "changelog",
        "cli", "co", "collab", "contact", "contact-sales", "cr", "cs", "cu", "customers", "cv", "cy", "da", "dashboard",
        "de", "dingtalk", "docs", "download", "dv", "dz", "ee", "el", "en", "en-gb", "en-us", "eo", "es", "es-419",
        "es-mx", "et", "eu", "fa", "favicon.ico", "ff", "fi", "files", "fj", "fo", "fr", "fr-ca", "ftp", "fy", "ga",
        "gd", "gl", "gn", "graphql", "gu", "gv", "ha", "he", "health", "healthz", "help", "hi", "ho", "home",
        "homepage", "hostmaster", "hr", "ht", "hu", "hy", "hz", "ia", "id", "ie", "ig", "ii", "ik", "inbox",
        "invitations", "invite", "io", "is", "issues", "it", "iu", "ja", "jv", "ka", "kg", "ki", "kj", "kk", "kl", "km",
        "kn", "ko", "kr", "ks", "ku", "kv", "kw", "ky", "la", "lark", "lb", "legal", "lg", "li", "licensing", "ln",
        "lo", "login", "logout", "lt", "lu", "lv", "mail", "manifest.json", "members", "metrics", "mg", "mh", "mi",
        "mk", "ml", "mn", "mr", "ms", "mt", "multica", "my", "my-issues", "na", "nb", "nd", "ne", "new", "ng", "nl",
        "nn", "no", "noreply", "notifications", "nr", "nv", "ny", "oauth", "oc", "oj", "om", "onboarding", "or", "os",
        "pa", "password", "pi", "ping", "pl", "postmaster", "press", "pricing", "privacy", "product", "profile",
        "projects", "ps", "pt", "pt-br", "pt-pt", "public", "qu", "readyz", "reset", "rm", "rn", "ro", "robots.txt",
        "ru", "runtimes", "rw", "sa", "sc", "sd", "sdk", "se", "search", "security", "settings", "sg", "si", "signin",
        "signout", "signup", "sitemap.xml", "sk", "skills", "sl", "slack", "sm", "sn", "so", "solutions", "sq",
        "squads", "sr", "ss", "st", "static", "status", "su", "support", "sv", "sw", "ta", "te", "teams", "telegram",
        "terms", "tg", "th", "ti", "tk", "tl", "tn", "to", "tokens", "tr", "ts", "tt", "tw", "ty", "ug", "uk",
        "uploads", "ur", "usage", "usecases", "uz", "v1", "v2", "ve", "verify", "vi", "views", "vo", "wa", "webhooks",
        "webmaster", "wecom", "wo", "workspaces", "ws", "www", "xh", "yi", "yo", "za", "zh", "zh-cn", "zh-hans",
        "zh-hant", "zh-hk", "zh-tw", "zu",
    ]
}

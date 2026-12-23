import AppKit
import Foundation

struct MusicSnapshot: Identifiable, Equatable {
    let id: String
    var source: String
    var title: String
    var artist: String
    var playing: Bool
    var controls: [String]
    var metadataOnly = false
}

struct MediaDiscovery {
    var sources: [MusicSnapshot] = []
    var error: String?
    var needsAccessibility = false
    var nativeStatus: String?
}

enum MusicService {
    static let browserJavaScriptHint = "В браузере открой «Вид» → «Разработчикам» → «Разрешить JavaScript из событий Apple»."

    private struct BrowserPayload: Decodable {
        let kind: String
        let title: String
        let artist: String
        let playing: Bool
        let controls: [String]
    }

    private static let browsers = [
        ("ru.yandex.desktop.yandex-browser", "Яндекс Браузер"),
        ("com.yandex.desktop.yandex-browser", "Яндекс Браузер"),
        ("com.google.Chrome", "Chrome"), ("com.microsoft.edgemac", "Edge"),
        ("com.brave.Browser", "Brave")
    ]
    private static let allowedActions = ["play", "prev", "next", "like", "dislike"]

    private static func javascript(action: String) -> String {
        let safeAction = allowedActions.contains(action) ? action : ""
        return #"""
        (() => {
          const action = '\#(safeAction)';
          const host = location.hostname.toLowerCase();
          const ya = ['music.yandex.ru','music.yandex.com','music.yandex.by','music.yandex.kz','music.yandex.uz'].includes(host);
          const yt = ['youtube.com','www.youtube.com','m.youtube.com','music.youtube.com'].includes(host);
          const vk = ['vkvideo.ru','www.vkvideo.ru','video.vk.com'].includes(host)
            || (host === 'vk.com' && /^\/video(?:\/|[-_?]|$)/.test(location.pathname));
          if (!ya && !yt && !vk) return '';
          if (yt && !(/^\/(watch|shorts|live)(\/|$)/.test(location.pathname)
            || (host === 'music.youtube.com' && location.pathname === '/watch'))) return '';
          const media = [...document.querySelectorAll(ya ? 'audio,video' : 'video')]
            .sort((a,b) => Number(a.paused || a.ended) - Number(b.paused || b.ended))[0];
          const player = yt ? document.querySelector('#movie_player') : null;
          const meta = navigator.mediaSession?.metadata;
          const videoData = (() => {
            try { return player && typeof player.getVideoData === 'function' ? player.getVideoData() : null; }
            catch (_) { return null; }
          })();
          if (!media && !videoData?.title && !(ya && meta?.title)) return '';
          const visible = el => !!el && el.getBoundingClientRect().width > 0 && el.getBoundingClientRect().height > 0;
          const label = el => (el.getAttribute('aria-label') || el.getAttribute('title') || '').trim();
          const root = ya ? document.querySelector('[data-test-id="PLAYER_BAR"], [class*="PlayerBar"], [class*="playerBar"], [class*="playerControls"]') || document : yt ? document.querySelector('ytd-watch-metadata, #top-level-buttons-computed, #actions')
            : document.querySelector('.video_box_wrap, .videoplayer, [data-testid="video-player"]');
          const patterns = {
            play: /^(пауза|воспроизвести|воспроизведение|play|pause)(\b|$)/i,
            prev: /^(предыдущ(ий|ая)( трек| песня| видео)?|previous( track| video)?)(\b|$)/i,
            next: /^(следующ(ий|ая)( трек| песня| видео)?|next( track| video)?)(\b|$)/i,
            like: /^(нравится|мне нравится|поставить лайк|добавить в любимые|like( this video)?|add to liked tracks)([ .,!]|$)/i,
            dislike: /^(не нравится|дизлайк|dislike( this video)?)([ .,!]|$)/i
          };
          const find = key => {
            if (!root) return null;
            const matches = [...root.querySelectorAll('button,[role=button]')]
              .filter(el => visible(el) && patterns[key].test(label(el)));
            /* A page-wide search must not select a different track's rating button. */
            return ya && root === document && (key === 'like' || key === 'dislike')
              ? (matches.length === 1 ? matches[0] : null) : matches[0];
          };
          const method = key => yt && player && (
            key === 'prev' && typeof player.previousVideo === 'function'
            || key === 'next' && typeof player.nextVideo === 'function');
          const controls = ['play','prev','next','like','dislike'].filter(key =>
            (key === 'play' && !!media) || method(key) || !!find(key));
          if (action && controls.includes(action)) {
            if (action === 'play' && media) {
              if (media.paused) { const result = media.play(); if (result?.catch) result.catch(()=>{}); }
              else media.pause();
            } else if (method(action)) {
              if (action === 'prev') player.previousVideo(); else player.nextVideo();
            } else { find(action)?.click(); }
          }
          const og = name => document.querySelector('meta[property="' + name + '"]')?.content || '';
          const ytTitle = () => videoData?.title || og('og:title') || meta?.title
            || document.querySelector('ytd-watch-metadata h1, #title h1')?.textContent?.trim()
            || document.title.replace(/ - YouTube$/, '');
          const title = ya ? meta?.title : yt ? ytTitle()
            : og('og:title') || meta?.title || document.title;
          const artist = ya ? meta?.artist : yt ? videoData?.author || meta?.artist : meta?.artist;
          if (!title) return '';
          return JSON.stringify({kind:ya?'yandex':yt?'youtube':'vk', title:String(title),
            artist:String(artist || ''), playing:!!media && !media.paused && !media.ended, controls});
        })()
        """#
    }

    private static func appleString(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
    }

    private static func scanBrowser(_ browser: String, name: String, action: String, target: String?) -> MediaDiscovery {
        let scanJS = appleString(javascript(action: ""))
        let actionJS = appleString(javascript(action: action))
        let route = appleString(target ?? "")
        // URL checks are repeated in JavaScript using exact host names before any DOM access.
        // Restrict both script execution and the metadata-only fallback to video pages.
        let youtubeVideos = ["https://youtube.com", "https://www.youtube.com", "https://m.youtube.com"]
            .flatMap { host in ["/watch?", "/shorts/", "/live/"].map { host + $0 } }
        let domains = [
            "https://music.yandex.ru/", "https://music.yandex.com/", "https://music.yandex.by/",
            "https://music.yandex.kz/", "https://music.yandex.uz/",
            "https://vkvideo.ru/", "https://www.vkvideo.ru/", "https://video.vk.com/", "https://vk.com/video"
        ] + youtubeVideos
        let condition = domains.map { "u starts with \"\($0)\"" }.joined(separator: " or ")
        let youtubeCondition = youtubeVideos.map { "u starts with \"\($0)\"" }.joined(separator: " or ")
        let script = """
        set outputText to ""
        tell application id "\(browser)"
          with timeout of 8 seconds
            repeat with w in windows
              repeat with t in tabs of w
                try
                  set u to URL of t
                  if \(condition) then
                    set routeID to "\(browser)|" & (id of w as text) & "|" & (id of t as text)
                    set jsCode to "\(scanJS)"
                    if routeID is "\(route)" then set jsCode to "\(actionJS)"
                    set resultJSON to ""
                    try
                      set resultJSON to execute t javascript jsCode
                    on error errMsg number errNum
                      if errNum is 12 and errMsg contains "JavaScript" then
                        set outputText to outputText & "__blocked__" & linefeed
                      else
                        set outputText to outputText & "__script_error__" & linefeed
                      end if
                    end try
                    if resultJSON is not missing value and resultJSON is not "" then
                      set outputText to outputText & routeID & "~~~" & resultJSON & linefeed
                    else if \(youtubeCondition) then
                      try
                        set tabTitle to my flattenTitle(title of t as text)
                        if tabTitle is not "" then set outputText to outputText & routeID & "~~~__youtube_tab__" & tabTitle & linefeed
                      end try
                    end if
                  end if
                end try
              end repeat
            end repeat
          end timeout
        end tell
        return outputText

        on flattenTitle(valueText)
          set oldDelimiters to AppleScript's text item delimiters
          set AppleScript's text item delimiters to {return, linefeed}
          set parts to text items of valueText
          set AppleScript's text item delimiters to " "
          set flattened to parts as text
          set AppleScript's text item delimiters to oldDelimiters
          if (length of flattened) > 512 then set flattened to text 1 thru 512 of flattened
          return flattened
        end flattenTitle
        """
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                return MediaDiscovery(error: "Проверь доступ к \(name) в «Конфиденциальность и безопасность» → «Автоматизация».")
            }
            let output = String(decoding: data, as: UTF8.self)
            var result = MediaDiscovery()
            for line in output.split(separator: "\n") {
                if line == "__blocked__" {
                    result.error = "JavaScript из событий Apple отключён в \(name). \(browserJavaScriptHint)"
                    continue
                }
                if line == "__script_error__" {
                    if result.error == nil { result.error = "Не удалось прочитать проигрыватель в \(name). Проверь разрешение JavaScript из событий Apple." }
                    continue
                }
                guard let separator = line.range(of: "~~~") else { continue }
                let id = String(line[..<separator.lowerBound])
                let body = line[separator.upperBound...]
                if body.hasPrefix("__youtube_tab__") {
                    var title = String(body.dropFirst("__youtube_tab__".count))
                    if title.hasSuffix(" - YouTube") { title.removeLast(" - YouTube".count) }
                    if !title.isEmpty {
                        result.sources.append(MusicSnapshot(id: id, source: "YouTube · \(name)", title: title,
                            artist: "", playing: false, controls: [], metadataOnly: true))
                    }
                    continue
                }
                guard
                      let payload = try? JSONDecoder().decode(BrowserPayload.self,
                          from: Data(body.utf8)) else { continue }
                let source: String
                switch payload.kind {
                case "yandex": source = "Яндекс Музыка · \(name)"
                case "youtube": source = "YouTube · \(name)"
                case "vk": source = "VK Видео · \(name)"
                default: continue
                }
                result.sources.append(MusicSnapshot(id: id, source: source, title: payload.title,
                    artist: payload.artist, playing: payload.playing,
                    controls: payload.controls.filter { allowedActions.contains($0) }))
            }
            return result
        } catch { return MediaDiscovery(error: "Не удалось подключиться к \(name)") }
    }

    static func fetch(action: String = "", target: String? = nil) -> MediaDiscovery {
        var result = MediaDiscovery()
        if NativeMusicService.running {
            if NativeMusicService.trusted {
                if target == NativeMusicService.sourceID, allowedActions.contains(action) {
                    NativeMusicService.perform(action)
                }
                if let native = NativeMusicService.snapshot() {
                    result.sources.append(native)
                } else {
                    result.nativeStatus = "Доступ разрешён, но плеер Яндекс Музыки не найден. Открой окно приложения с треком."
                }
            } else {
                result.needsAccessibility = true
                result.nativeStatus = "У приложения нет доступа к элементам Яндекс Музыки."
            }
        }
        for (browser, name) in browsers where !NSRunningApplication.runningApplications(withBundleIdentifier: browser).isEmpty {
            let discovery = scanBrowser(browser, name: name, action: action, target: target)
            result.sources += discovery.sources
            if result.error == nil { result.error = discovery.error }
        }
        return result
    }
}

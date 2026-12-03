import Foundation

/// 画面に出す文字を、Mac の言語に合わせて日本語か英語にする
/// （どちらで表示するかは、アプリに入っている ja.lproj・en.lproj と Mac の言語の設定から macOS が決める）
public enum Lang {
    public static let isJapanese = Bundle.main.preferredLocalizations.first?.hasPrefix("ja") ?? false
}

/// 日本語と英語を並べて書き、いまの言語のほうを返す
public func L(_ ja: String, _ en: String) -> String {
    Lang.isJapanese ? ja : en
}

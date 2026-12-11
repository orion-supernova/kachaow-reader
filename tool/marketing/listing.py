#!/usr/bin/env python3
"""Store listing copy (App Store + Google Play, EN + TR) -> listing.md.

Every field is checked against its store limit; the script fails if one is
over. Claims are limited to what the 1.0.28 code does (see lib/).

  python3 tool/marketing/listing.py ../store_assets/listing.md
"""
import sys

LIMITS = {
    'as_name': 30, 'as_subtitle': 30, 'as_promo': 170, 'as_description': 4000,
    'as_keywords': 100, 'as_whats_new': 4000,
    'gp_title': 30, 'gp_short': 80, 'gp_full': 4000,
}

LABELS = {
    'as_name': 'App Store · App name',
    'as_subtitle': 'App Store · Subtitle',
    'as_promo': 'App Store · Promotional text',
    'as_keywords': 'App Store · Keywords',
    'as_description': 'App Store · Description',
    'as_whats_new': "App Store · What's New (1.0.28)",
    'gp_title': 'Google Play · App title',
    'gp_short': 'Google Play · Short description',
    'gp_full': 'Google Play · Full description',
}

EN_DESC = """Ka-Chaow Reader helps you read more, with less effort. Bring your own books and read them the way that suits the moment: turn the pages, listen, follow a guided highlight, or let Ka-Chaow flash one word at a time while your eyes stay still.

FOUR WAYS TO READ
• Ka-Chaow: one word at a time, centred on a red focus letter, with natural pauses at commas and full stops. Prefer phrases? Flash a whole sentence instead.
• Guided: the page lights up word by word or sentence by sentence at your pace, and turns itself.
• Listen: the book is read aloud while the words light up as they are spoken.
• Read: a calm, paper-like page with page curl, slide or scroll.
Switch modes any time; your place comes with you.

YOUR SPEED, YOUR RULES
Set your words per minute and change it on the fly. A gentle ramp eases you in, and longer or rarer words get a little extra time.

LISTEN YOUR WAY
• Free system voices, plus free downloadable on-device voices, including Advanced voices with richer, more human reading. Offline and private.
• Change the speed live while it reads.
• Sleep timer: minutes or end of chapter.
• Lock-screen playback controls.

BRING ANY BOOK
EPUB, PDF, DOCX, TXT, Markdown, HTML, RTF, ODT, FB2, MOBI and AZW3 (DRM-free). Imports are cleaned up for comfortable reading: running headers and footers removed, broken lines and hyphens rejoined, headings found. Scanned PDFs are read with on-device text recognition.

MAKE EVERY PAGE YOURS
Reading fonts including OpenDyslexic and Atkinson Hyperlegible Next (all ten with Pro). Adjust size, line and paragraph spacing, margins, indents and weight. Careful hyphenation in English and Turkish, page themes from paper to pure black, warm light after sunset, colour overlays and an optional line guide.

BUILD A READING HABIT
Set a daily goal, keep your streak going and celebrate milestones with a shareable card. See today, this week and your streak at a glance.

HIGHLIGHTS AND NOTES
Highlight passages, write notes, add bookmarks, search the whole book and look up words.

STAY FOCUSED
Focused reading rounds with breaks, rest reminders and optional background noise (white, pink or brown).

KA-CHAOW PRO
Everything above is free. Pro adds:
• Studio Voices: try studio-quality cloud narration for about 30 minutes a month (internet connection required).
• Export highlights and notebooks.
• The full font and page-theme library.
• Your whole reading story: full history and charts.
• Unlimited collections.

KA-CHAOW ULTRA
Everything in Pro, plus about 5 hours of Studio Voices every month and deeper answers from the cloud when you ask about your book.

Pro is available monthly, yearly with a 1-week free trial, or as a one-time lifetime purchase. Ultra is available monthly or yearly. Subscriptions renew automatically unless cancelled at least 24 hours before the end of the current period; manage them in your App Store account settings.

No account needed. Your library is stored on your device.

Available in English and Turkish."""

EN_WHATS_NEW = """Welcome to Ka-Chaow Reader 1.0!
• Four ways to read: Ka-Chaow, Guided, Listen and Read.
• Import EPUB, PDF, DOCX, TXT, MOBI and more.
• Listen with system and on-device voices, live speed control and a sleep timer.
• Daily goals, streaks and celebrations.
• English and Turkish.
Thanks for reading with us. We'd love to hear what you think."""

TR_DESC = """Ka-Chaow Reader ile daha çok okursun, hem de daha az yorularak. Kendi kitaplarını ekle, o an nasıl istiyorsan öyle oku: sayfaları çevir, dinle, rehberli vurguyu takip et ya da Ka-Chaow ile kelimeler tek tek gelsin, gözlerin sabit kalsın.

DÖRT OKUMA BİÇİMİ
• Ka-Chaow: Kelimeler tek tek, kırmızı odak harfinin üstünde belirir. Virgülde ve noktada doğal bir şekilde duraksar. İstersen kelime kelime değil, cümle cümle oku.
• Rehberli: Sayfa senin hızında kelime kelime ya da cümle cümle aydınlanır, sayfayı da kendisi çevirir.
• Dinle: Kitap sesli okunur, okunan kelimeler ekranda yanar.
• Oku: Kâğıt hissi veren sakin bir sayfa. Sayfaları kıvırarak ya da kaydırarak çevir, istersen tek uzun bir sayfa gibi aşağı kaydır.
Modu istediğin zaman değiştir, kaldığın yer kaybolmaz.

HIZI SEN BELİRLE
Dakikadaki kelime sayısını ayarla, okurken de değiştir. Okuma yavaş yavaş hızlanarak başlar. Uzun ya da az rastlanan kelimelerde biraz daha bekler, anlamı kaçırmazsın.

İSTEDİĞİN GİBİ DİNLE
• Ücretsiz sistem seslerini kullan ya da ücretsiz sesleri cihazına indirip internetsiz dinle. Daha doğal, insana yakın okuyan Gelişmiş sesler de bunlara dahil.
• Okuma sürerken hızı anında değiştir.
• Uyku zamanlayıcısı: istediğin dakika sonunda ya da bölüm bitince.
• Kilit ekranından oynat, duraklat.

HER KİTABINI GETİR
EPUB, PDF, DOCX, TXT, Markdown, HTML, RTF, ODT, FB2, MOBI ve AZW3 (DRM'siz). Ka-Chaow eklediğin kitabı rahat okuman için toparlar: sayfa üst ve alt bilgilerini ayıklar, bölünmüş satırları ve kelimeleri birleştirir, başlıkları bulur. Taranmış PDF'leri de cihazında metin tanımayla okur.

SAYFANI KENDİNE GÖRE AYARLA
OpenDyslexic ve Atkinson Hyperlegible Next dahil okuma yazı tipleri (on yazı tipinin tamamı Pro'da). Boyutu, satır ve paragraf aralığını, kenar boşluklarını, girintiyi ve kalınlığı ayarla. Türkçe ve İngilizce metinlerde heceleme özenle yapılır. Kâğıt beyazından kapkaraya bir sayfa teması seç. Gün batımından sonra sıcak ışık kendiliğinden açılsın, istersen renk filtresi ya da satır kılavuzu kullan.

OKUMAYI ALIŞKANLIK YAP
Günlük hedefini koy, serini bozma, her başarını paylaşılabilir bir kartla kutla. Bugünü, bu haftayı ve serini tek bakışta gör.

VURGULAR VE NOTLAR
Beğendiğin yerleri vurgula, not al, yer imi ekle, bütün kitapta arama yap, kelimelerin anlamına bak.

ODAĞINI KORU
Molalı odak turlarıyla oku, göz molası hatırlatmalarını aç. İstersen arka planda beyaz, pembe ya da kahverengi gürültü çalsın.

KA-CHAOW PRO
Yukarıdaki her şey ücretsiz. Pro ile gelenler:
• Stüdyo Sesler: Stüdyo kalitesindeki bulut sesleri her ay yaklaşık 30 dakika dene (internet bağlantısı gerekir).
• Vurgularını ve notlarını dışa aktar.
• Tüm yazı tipleri ve sayfa temaları.
• Okuma geçmişinin tamamını grafiklerle gör.
• Sınırsız koleksiyon.

KA-CHAOW ULTRA
Pro'daki her şeye ek olarak her ay yaklaşık 5 saat Stüdyo Sesler dinleyebilir, kitabın hakkında sorduğun sorulara buluttan daha kapsamlı yanıtlar alabilirsin.

Pro'yu aylık, yıllık (1 hafta ücretsiz deneme ile) ya da tek seferlik ödemeyle ömür boyu alabilirsin. Ultra'yı aylık ya da yıllık abonelikle alabilirsin. Abonelikler, dönem bitmeden en az 24 saat önce iptal edilmezse kendiliğinden yenilenir. Aboneliklerini App Store hesap ayarlarından yönetebilirsin.

Hesap açmana gerek yok. Kitaplığın cihazında saklanır.

Uygulamayı Türkçe ve İngilizce kullanabilirsin."""

TR_WHATS_NEW = """Ka-Chaow Reader 1.0'a hoş geldin!
• Dört okuma biçimi: Ka-Chaow, Rehberli, Dinle ve Oku.
• EPUB, PDF, DOCX, TXT, MOBI ve daha fazlasını içe aktar.
• Sistem ve cihaz sesleriyle dinle, hızı anında ayarla, uyku zamanlayıcısı kur.
• Günlük hedefler, seriler ve kutlamalar.
• Türkçe ve İngilizce.
Bizimle okuduğun için teşekkürler. Düşüncelerini duymayı çok isteriz."""


def play(desc):
    """Google Play variant: no iOS-only items or App Store wording."""
    out = []
    for line in desc.split('\n'):
        line = line.replace('App Store account settings', 'Google Play subscriptions')
        line = line.replace('App Store hesap ayarlarından', 'Google Play aboneliklerinden')
        out.append(line)
    return '\n'.join(out)


COPY = {
    'en': {
        'as_name': 'Ka-Chaow Reader: Speed Reading',
        'as_subtitle': 'Read faster. Focus. Listen.',
        'as_promo': 'Read one word at a time, let a guided highlight set the pace, or listen with the words lit. Bring your EPUB, PDF and DOCX books and build a daily habit.',
        'as_keywords': 'rsvp,speedread,ebook,epub,pdf,docx,tts,narrator,audiobook,dyslexia,habit,streak,goals,library,mobi',
        'as_description': EN_DESC,
        'as_whats_new': EN_WHATS_NEW,
        'gp_title': 'Ka-Chaow Reader: Speed Reading',
        'gp_short': 'Read faster with one-word focus, guided pages and read-aloud for your books.',
        'gp_full': play(EN_DESC),
    },
    'tr': {
        'as_name': 'Ka-Chaow Reader: Hızlı Okuma',
        'as_subtitle': 'Hızlı oku, odaklan, dinle',
        'as_promo': 'Kelimeleri tek tek oku, rehberli vurguyla tempoyu koru ya da kitabını dinle. EPUB, PDF ve DOCX kitaplarını ekle, okumayı alışkanlık hâline getir.',
        'as_keywords': 'kitap,ekitap,epub,pdf,sesli,seslikitap,okuyucu,odak,disleksi,okumatakibi,hedef,seri,rsvp,dinle',
        'as_description': TR_DESC,
        'as_whats_new': TR_WHATS_NEW,
        'gp_title': 'Ka-Chaow Reader: Hızlı Okuma',
        'gp_short': 'Kelimeleri tek tek oku, rehberli vurguyla ilerle ya da kitabını sesli dinle.',
        'gp_full': play(TR_DESC),
    },
}


def main(out):
    bad = []
    md = ['# Ka-Chaow Reader 1.0.28 · Store listing copy', '',
          'Generated by `tool/marketing/listing.py` (wt/marketing). Character counts are',
          'Unicode code points, which is how App Store Connect and Play Console count.',
          'Keywords use no spaces after commas (Apple counts every character).', '',
          'Naming: on-device voices (incl. **Advanced voices**, TR **Gelişmiş sesler**) are free downloads.',
          'Cloud voices are **Studio Voices** (TR **Stüdyo Sesler**), provided by us: a monthly',
          'preview in Pro (about 30 min), about 5 hours a month in Ultra.',
          'No vendor or competitor names appear anywhere.', '']
    for locale, title in [('en', 'English (en-US)'), ('tr', 'Turkish (tr)')]:
        md += [f'## {title}', '']
        for key, label in LABELS.items():
            text = COPY[locale][key]
            n = len(text)
            limit = LIMITS[key]
            if n > limit:
                bad.append(f'{locale} {key}: {n} > {limit}')
            if key == 'as_keywords' and ' ' in text:
                bad.append(f'{locale} keywords contain spaces')
            md += [f'### {label} — {n}/{limit}', '', '```', text, '```', '']
    if bad:
        sys.exit('Over limit:\n' + '\n'.join(bad))
    open(out, 'w').write('\n'.join(md))
    print('wrote', out)


if __name__ == '__main__':
    main(sys.argv[1])

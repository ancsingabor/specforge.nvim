-- Helper language: bundled ISO 639-1 table and normalization of
-- vim.g.specforge.helper_language (default 'hu'). Works offline.
local M = {}

M.DEFAULT = 'hu'

-- ISO 639-1 codes and English names. Alternative English names follow ';'.
local TABLE = [[
aa Afar|ab Abkhazian|ae Avestan|af Afrikaans|ak Akan|am Amharic|an Aragonese|ar Arabic|as Assamese|av Avaric|
ay Aymara|az Azerbaijani|ba Bashkir|be Belarusian|bg Bulgarian|bi Bislama|bm Bambara|bn Bengali;Bangla|
bo Tibetan|br Breton|bs Bosnian|ca Catalan;Valencian|ce Chechen|ch Chamorro|co Corsican|cr Cree|cs Czech|
cu Church Slavic;Old Church Slavonic|cv Chuvash|cy Welsh|da Danish|de German|dv Divehi;Dhivehi;Maldivian|
dz Dzongkha|ee Ewe|el Greek;Modern Greek|en English|eo Esperanto|es Spanish;Castilian|et Estonian|eu Basque|
fa Persian;Farsi|ff Fulah|fi Finnish|fj Fijian|fo Faroese|fr French|fy Western Frisian;Frisian|ga Irish|
gd Scottish Gaelic;Gaelic|gl Galician|gn Guarani|gu Gujarati|gv Manx|ha Hausa|he Hebrew|hi Hindi|ho Hiri Motu|
hr Croatian|ht Haitian;Haitian Creole|hu Hungarian|hy Armenian|hz Herero|ia Interlingua|id Indonesian|
ie Interlingue;Occidental|ig Igbo|ii Sichuan Yi;Nuosu|ik Inupiaq|io Ido|is Icelandic|it Italian|iu Inuktitut|
ja Japanese|jv Javanese|ka Georgian|kg Kongo|ki Kikuyu;Gikuyu|kj Kuanyama;Kwanyama|kk Kazakh|
kl Kalaallisut;Greenlandic|km Khmer;Central Khmer|kn Kannada|ko Korean|kr Kanuri|ks Kashmiri|ku Kurdish|kv Komi|
kw Cornish|ky Kyrgyz;Kirghiz|la Latin|lb Luxembourgish;Letzeburgesch|lg Ganda|li Limburgish;Limburgan|
ln Lingala|lo Lao|lt Lithuanian|lu Luba-Katanga|lv Latvian|mg Malagasy|mh Marshallese|mi Maori|mk Macedonian|
ml Malayalam|mn Mongolian|mr Marathi|ms Malay|mt Maltese|my Burmese|na Nauru|nb Norwegian Bokmal;Bokmal|
nd North Ndebele|ne Nepali|ng Ndonga|nl Dutch;Flemish|nn Norwegian Nynorsk;Nynorsk|no Norwegian|
nr South Ndebele|nv Navajo;Navaho|ny Chichewa;Chewa;Nyanja|oc Occitan|oj Ojibwa|om Oromo|or Oriya;Odia|
os Ossetian;Ossetic|pa Punjabi;Panjabi|pi Pali|pl Polish|ps Pashto;Pushto|pt Portuguese|qu Quechua|
rm Romansh|rn Rundi|ro Romanian;Moldavian;Moldovan|ru Russian|rw Kinyarwanda|sa Sanskrit|sc Sardinian|
sd Sindhi|se Northern Sami|sg Sango|si Sinhala;Sinhalese|sk Slovak|sl Slovenian;Slovene|sm Samoan|sn Shona|
so Somali|sq Albanian|sr Serbian|ss Swati|st Southern Sotho|su Sundanese|sv Swedish|sw Swahili|ta Tamil|
te Telugu|tg Tajik|th Thai|ti Tigrinya|tk Turkmen|tl Tagalog|tn Tswana|to Tonga|tr Turkish|ts Tsonga|tt Tatar|
tw Twi|ty Tahitian|ug Uyghur;Uighur|uk Ukrainian|ur Urdu|uz Uzbek|ve Venda|vi Vietnamese|vo Volapuk|
wa Walloon|wo Wolof|xh Xhosa|yi Yiddish|yo Yoruba|za Zhuang;Chuang|zh Chinese|zu Zulu
]]

local by_code, by_name = {}, {}
for entry in TABLE:gsub('\n', ''):gmatch('[^|]+') do
  local code, names = entry:match('^(%l%l) (.+)$')
  if code then
    local first
    for name in names:gmatch('[^;]+') do
      first = first or name
      by_name[name:lower()] = code
    end
    by_code[code] = first
  end
end
M._by_code = by_code

--- Normalize a code or English name. Returns code, english_name, unknown.
--- An unknown value returns 'hu' with unknown = true.
function M.normalize(value)
  if type(value) == 'string' then
    local v = vim.trim(value):lower()
    if by_code[v] then
      return v, by_code[v], false
    end
    local code = by_name[v]
    if code then
      return code, by_code[code], false
    end
  end
  return M.DEFAULT, by_code[M.DEFAULT], true
end

function M.name(code)
  return by_code[code]
end

local warned = {}

--- The configured helper language. An unknown value is reported once per
--- session with vim.notify and treated as Hungarian.
function M.current()
  local cfg = vim.g.specforge
  local value = type(cfg) == 'table' and cfg.helper_language or nil
  if value == nil then
    value = M.DEFAULT
  end
  local code, name, unknown = M.normalize(value)
  if unknown then
    local key = tostring(value)
    if not warned[key] then
      warned[key] = true
      vim.notify(string.format('SpecForge: unknown helper_language %q; using Hungarian (hu).', key),
        vim.log.levels.WARN)
    end
  end
  return code, name, unknown
end

--- Forget reported warnings (tests only).
function M._reset()
  warned = {}
end

return M

export type PlaceCover = {
  src: string
  sourceUrl: string
  author: string
  license: string
  licenseUrl?: string
}

// Reviewed Commons photographs for the exact catalogue IDs in migration 031.
// Never substitute another destination's photo for an unknown place.
function commons(directory: string, file: string, author: string, license: string, licenseUrl?: string): PlaceCover {
  const name = encodeURIComponent(file.replaceAll(' ', '_'))
  return {
    src: 'https://thumb.wikimedia.org/wikipedia/commons/thumb/' + directory + '/' + name + '/960px-' + name,
    sourceUrl: 'https://commons.wikimedia.org/wiki/File:' + name,
    author, license, licenseUrl,
  }
}

const covers: Readonly<Record<string, PlaceCover>> = {
  'wd-Q10752403': commons('5/52', "Cầu thê húc Hà nội vietnam - panoramio.jpg", "trungydang", "CC BY 3.0", "https://creativecommons.org/licenses/by/3.0/"),
  'wd-Q3232879': commons('a/a3', "Ben Thanh market in Vietnam (340932410).jpg", "MrTMan", "CC BY-SA 2.0", "https://creativecommons.org/licenses/by-sa/2.0/"),
  'wd-Q10748819': commons('a/af', "Chợ Đà Lạt toàn cảnh.jpg", "DHN", "CC BY-SA 3.0", "https://creativecommons.org/licenses/by-sa/3.0/"),
  'wd-Q25281': commons('9/90', "Dalat market, Vietnam.jpg", "Roy Kim", "CC BY 2.0", "https://creativecommons.org/licenses/by/2.0/"),
  'wd-Q135786568': commons('e/e7', "ThapRua.jpg", "cloud.shepherd", "CC BY 2.0", "https://creativecommons.org/licenses/by/2.0/"),
  'wd-Q25418139': commons('4/4d', "Hội An, Chùa Cầu, 2020-01 CN-02.jpg", "Steffen Schmitz (Carschten)", "CC BY-SA 4.0", "https://creativecommons.org/licenses/by-sa/4.0/"),
  'wd-Q1134533': commons('e/e0', "Turtle Tower c2006.jpg", "Lilli Ann", "Public domain"),
  'wd-Q7395483': commons('e/e4', "Sa Pa Town.jpg", "Christophe95", "CC BY-SA 4.0", "https://creativecommons.org/licenses/by-sa/4.0/"),
  'wd-Q190128': commons('2/2d', "Halong Bay in Vietnam.jpg", "Thomas Hirsch / Ravn", "CC BY-SA 3.0", "https://creativecommons.org/licenses/by-sa/3.0/"),
  'wd-Q146695': commons('6/6e', "Bai-sao-phu-quoc-tuonglamphotos.jpg", "Trantuonglam", "CC BY-SA 4.0", "https://creativecommons.org/licenses/by-sa/4.0/"),
}

export function placeCover(id: string): PlaceCover | undefined {
  return Object.hasOwn(covers, id) ? covers[id] : undefined
}
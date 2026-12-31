import { fileURLToPath } from 'node:url'
import PDFDocument from 'pdfkit'
import type { Bill, BillPart } from './service.ts'

const font = (weight: string) =>
  fileURLToPath(new URL(`../../fonts/NotoSansDevanagari-${weight}.ttf`, import.meta.url))
const nepali = (options: Intl.NumberFormatOptions) => new Intl.NumberFormat('ne-NP', options)
const money = nepali({ minimumFractionDigits: 2, maximumFractionDigits: 2 })
const count = nepali({ maximumFractionDigits: 2 })
const plain = nepali({ useGrouping: false })
const digits = (text: string) => text.replace(/\d/g, (d) => plain.format(Number(d)))

const photoSize = 60
const logoSize = 72
const padding = 6

/** The bill as an A4 page to print or send. photos has the pictures by their key. */
export function billPdf(bill: Bill, photos: Map<string, Buffer>): Promise<Buffer> {
  const doc = new PDFDocument({ size: 'A4', margin: 48, info: { Title: `Bill ${bill.number}` } })
  const chunks: Buffer[] = []
  const done = new Promise<Buffer>((resolve, reject) => {
    doc.on('data', (chunk) => chunks.push(chunk))
    doc.on('end', () => resolve(Buffer.concat(chunks)))
    doc.on('error', reject)
  })
  doc.registerFont('regular', font('Regular')).registerFont('bold', font('Bold'))
  const line = (text: string, size = 11, weight = 'regular', align: 'left' | 'center' | 'right' = 'left') =>
    doc.font(weight).fontSize(size).text(text, { align })

  const { seller } = bill
  const shows = (part: BillPart) => !seller.hides?.includes(part)
  const { left, right: rightMargin, top } = doc.page.margins
  const logo = shows('logo') ? photos.get(seller.logoKey ?? '') : undefined
  let inset = 0
  if (logo) {
    try {
      doc.image(logo, left, top, { fit: [logoSize, logoSize] })
      inset = logoSize + 12
    } catch {
      // A damaged logo must not stop the bill.
    }
  }
  // The same space on both sides, so that the name stays in the middle and never runs over the logo.
  const heading = (text: string, size = 11, weight = 'regular') =>
    doc.font(weight).fontSize(size).text(text, left + inset, doc.y, {
      align: 'center',
      width: doc.page.width - left - rightMargin - 2 * inset,
    })
  doc.y = top
  heading(seller.name, 20, 'bold')
  heading(seller.address)
  if (seller.phone && shows('phone')) heading(`फोन: ${seller.phone}`)
  if (shows('pan')) heading(`${bill.vatRate ? 'मू.अ.कर (VAT) दर्ता नं.' : 'स्थायी लेखा नं. (PAN)'}: ${seller.pan}`)
  doc.x = left
  if (inset) doc.y = Math.max(doc.y, top + logoSize)
  doc.moveDown()
  line(bill.vatRate ? 'कर बीजक (Tax Invoice)' : 'बिल', 16, 'bold', 'center')
  if (bill.voided) doc.fillColor('#b00020') && line('रद्द भएको (Cancelled)', 16, 'bold', 'center').fillColor('black')
  doc.moveDown()

  line(`बिल नं.: ${digits(bill.number)}`, 11, 'bold')
  line(`मिति: ${digits(bill.bsDate)}`)
  doc.moveDown(0.5)
  line(`ग्राहक: ${bill.customerName}`, 11, 'bold')
  if (bill.customerAddress) line(`ठेगाना: ${bill.customerAddress}`)
  if (bill.customerPan) line(`ग्राहकको PAN: ${bill.customerPan}`)
  doc.moveDown()

  const right = (text: string) => ({ text, align: { x: 'right' as const, y: 'center' as const } })
  const photoOf = (item?: Bill['items'][number]) => (shows('photo') ? photos.get(item?.photoKey ?? '') : undefined)
  const hasPhotos = bill.items.some(photoOf)
  // Lines that are not products have no code.
  const hasCodes = shows('code') && (hasPhotos || bill.items.some((item) => item.code))
  const labelSpan = 4 + Number(hasCodes) + Number(hasPhotos)
  const totals: [string, number][] = [['जम्मा', bill.subtotal]]
  if (bill.discount) totals.push(['छुट', -bill.discount])
  if (bill.vatRate) {
    totals.push(['कर लाग्ने रकम', bill.subtotal - bill.discount])
    totals.push([`मूल्य अभिवृद्धि कर ${count.format(bill.vatRate)}%`, bill.vat])
  }
  const table = doc.font('regular').fontSize(11).table({
    columnStyles: hasPhotos
      ? [30, photoSize + 2 * padding, ...(hasCodes ? [74] : []), '*', 54, 82, 88]
      : hasCodes ? [36, 76, '*', 56, 88, 98] : [36, '*', 60, 100, 110],
    // The first row is the heading.
    rowStyles: (row) => (photoOf(bill.items[row - 1]) ? { minHeight: photoSize + 2 * padding } : {}),
    defaultStyle: { padding, border: 0.5, borderColor: '#888888' },
  })
  table.row(
    [
      'क्र.',
      ...(hasPhotos ? ['फोटो'] : []),
      ...(hasCodes ? ['कोड'] : []),
      'विवरण',
      right('परिमाण'),
      right('दर (रु)'),
      right('रकम (रु)'),
    ].map((cell) => ({
      ...(typeof cell === 'string' ? { text: cell } : cell),
      font: { src: 'bold' },
      backgroundColor: '#eeeeee',
    })),
  )
  for (const [i, item] of bill.items.entries()) {
    table.row([
      count.format(i + 1),
      ...(hasPhotos ? [''] : []),
      ...(hasCodes ? [item.code ?? ''] : []),
      // On one line: pdfkit measures a line break wrongly and can cut off the text after it.
      item.size && shows('size') ? `${item.name}, साइज: ${item.size}` : item.name,
      right(count.format(item.quantity)),
      right(money.format(item.price)),
      right(money.format(item.amount)),
    ])
    const photo = photoOf(item)
    if (!photo) continue
    try {
      // The table cannot hold pictures. After a row, doc.y is its bottom edge, on whichever page it landed.
      doc.image(photo, doc.page.margins.left + 30 + padding, doc.y - padding - photoSize, {
        fit: [photoSize, photoSize],
        align: 'center',
        valign: 'center',
      })
    } catch {
      // A damaged photo must not stop the bill.
    }
  }
  for (const [label, amount] of totals) {
    table.row([{ ...right(label), colSpan: labelSpan }, right(money.format(amount))])
  }
  table.row([
    { ...right('कुल रकम'), colSpan: labelSpan, font: { src: 'bold' } },
    { ...right(money.format(bill.total)), font: { src: 'bold' } },
  ])
  table.end()
  doc.x = doc.page.margins.left
  if (shows('signature')) {
    doc.moveDown(4)
    line('..............................', 11, 'regular', 'right')
    line('हस्ताक्षर', 11, 'regular', 'right')
  }
  doc.end()
  return done
}

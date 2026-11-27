import {z} from 'zod';

export const invoiceIntegrityMinor=z.string().max(36).regex(/^(?:0|[1-9][0-9]{0,35})$/);
export const invoiceIntegrityCurrency=z.string().regex(/^[A-Z]{3}$/);
export const invoiceIntegrityMinorDigits=z.number().int().min(0).max(3);

// The decimal part is reconstructed from the original canonical minor-unit
// text. No currency amount is ever converted to a JavaScript number.
export function formatInvoiceIntegrityAmount(minor:unknown,precision:unknown,currency:unknown):string|null{
  const amount=invoiceIntegrityMinor.safeParse(minor),digits=invoiceIntegrityMinorDigits.safeParse(precision),
    code=invoiceIntegrityCurrency.safeParse(currency);
  if(!amount.success||!digits.success||!code.success)return null;
  const magnitude=amount.data.padStart(digits.data+1,'0');
  const whole=digits.data===0?magnitude:magnitude.slice(0,-digits.data);
  const fraction=digits.data===0?'':'.'+magnitude.slice(-digits.data);
  return code.data+' '+whole.replace(/\B(?=(\d{3})+(?!\d))/g,',')+fraction;
}

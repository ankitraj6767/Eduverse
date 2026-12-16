/** Read only the complete 200 JSON receipt required by the native cancellation route. */
export async function readLibraryCancellationReceipt(reply: Response): Promise<unknown> {
  const media = reply.headers.get('content-type');
  if (reply.status !== 200 || reply.headers.has('content-range') || !media || media.includes(',') ||
      media.split(';', 1)[0]?.trim().toLowerCase() !== 'application/json') {
    void reply.body?.cancel().catch(() => {});
    throw new Error('Unexpected library cancellation receipt');
  }
  return reply.json();
}

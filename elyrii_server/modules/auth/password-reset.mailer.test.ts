import { describe, expect, test } from 'bun:test';
import type SMTPTransport from 'nodemailer/lib/smtp-transport';
import type { SendMailOptions } from 'nodemailer';
import { PasswordResetMailer } from './password-reset.mailer';

const smtp = {
    PASSWORD_RESET_MAIL_PROVIDER: 'smtp', SMTP_HOST: 'smtp.example.test', SMTP_PORT: '587',
    SMTP_USER: 'fixture', SMTP_PASSWORD: 'local-fixture', SMTP_FROM: 'support@example.test',
};
describe('password reset email delivery', () => {
    test('sends a copyable code using authenticated TLS SMTP without logging credentials', async () => {
        let options: SMTPTransport.Options | undefined;
        let message: SendMailOptions | undefined;
        const mailer = new PasswordResetMailer(smtp, config => {
            options = config;
            return { async sendMail(mail) { message = mail; return { accepted: ['user@example.test'], rejected: [] }; } };
        });
        expect(mailer.available()).toBe(true);
        await mailer.send('user@example.test', 'fixture-code');
        expect(options).toMatchObject({ host: smtp.SMTP_HOST, port: 587, secure: false, requireTLS: true, forceAuth: true,
            tls: { rejectUnauthorized: true }, auth: { user: 'fixture', pass: 'local-fixture' }, debug: false, logger: false });
        expect(message?.to).toEqual({ address: 'user@example.test', name: '' });
        expect(message?.text).toContain('\nfixture-code\n');
        expect(message?.text).toContain('15 minutes');
        expect(message?.text).not.toContain('local-fixture');
    });
    test('port 465 uses implicit TLS and recipient rejection is a delivery failure', async () => {
        const mailer = new PasswordResetMailer({ ...smtp, SMTP_PORT: '465' }, options => {
            expect(options.secure).toBe(true);
            expect(options.forceAuth).toBe(true);
            return { async sendMail() { return { accepted: [], rejected: ['user@example.test'] }; } };
        });
        await expect(mailer.send('user@example.test', 'code')).rejects.toThrow('rejected');
    });
    test('missing or malformed configuration fails closed', () => {
        for (const env of [{}, { ...smtp, SMTP_PASSWORD: '' }, { ...smtp, SMTP_FROM: 'a@test.invalid\r\nBcc: other@test.invalid' },
            { ...smtp, SMTP_PORT: 'oops' }, { ...smtp, SMTP_SECURE: 'yes' }, { ...smtp, PASSWORD_RESET_MAIL_PROVIDER: 'unknown' },
            { PASSWORD_RESET_MAIL_WEBHOOK: 'http://example.test/mail', PASSWORD_RESET_MAIL_SECRET: 'fixture' },
            { PASSWORD_RESET_MAIL_WEBHOOK: 'https://example.test/mail?secret=x', PASSWORD_RESET_MAIL_SECRET: 'fixture' }]) {
            expect(new PasswordResetMailer(env).available()).toBe(false);
        }
    });
    test('retains the HTTPS webhook contract and rejects failures', async () => {
        let status = 202;
        const mockFetch = (async (url: URL, init: RequestInit) => {
            expect(url.href).toBe('https://mail.example.test/reset');
            expect(init.redirect).toBe('error');
            expect(init.headers).toMatchObject({ Authorization: 'Bearer fixture' });
            expect(JSON.parse(init.body as string)).toEqual({ template: 'password-reset', to: 'user@example.test', code: 'code', expiresInMinutes: 15 });
            return new Response(null, { status });
        }) as unknown as typeof fetch;
        const mailer = new PasswordResetMailer({ PASSWORD_RESET_MAIL_WEBHOOK: 'https://mail.example.test/reset', PASSWORD_RESET_MAIL_SECRET: 'fixture' }, undefined, mockFetch);
        expect(mailer.available()).toBe(true);
        await mailer.send('user@example.test', 'code');
        status = 500;
        await expect(mailer.send('user@example.test', 'code')).rejects.toThrow('delivery failed');
    });
});

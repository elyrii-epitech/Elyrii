import nodemailer, { type SendMailOptions } from 'nodemailer';
import type SMTPTransport from 'nodemailer/lib/smtp-transport';
import { z } from 'zod';
import type { ResetMailer } from './password-reset.service';

export interface AvailableResetMailer extends ResetMailer { available(): boolean }
type Environment = Record<string, string | undefined>;
type TransportFactory = (options: SMTPTransport.Options) => {
    sendMail(message: SendMailOptions): Promise<{ accepted: unknown[]; rejected: unknown[] }>;
};

const smtpSchema = z.object({
    host: z.string().min(1).regex(/^[a-zA-Z0-9.-]+$/),
    port: z.coerce.number().int().min(1).max(65535),
    secure: z.enum(['true', 'false']),
    user: z.string().min(1),
    password: z.string().min(1),
    from: z.email().max(254),
});

/** Direct SMTP delivery, with the original webhook contract as an explicit fallback. */
export class PasswordResetMailer implements AvailableResetMailer {
    constructor(
        private readonly env: Environment = Bun.env,
        private readonly transport: TransportFactory = options => nodemailer.createTransport(options),
        private readonly request: typeof fetch = fetch,
    ) {}

    private configuration() {
        const provider = this.env.PASSWORD_RESET_MAIL_PROVIDER ?? (this.env.SMTP_HOST ? 'smtp' : 'webhook');
        if (provider === 'smtp') {
            const port = this.env.SMTP_PORT ?? '587';
            const parsed = smtpSchema.safeParse({
                host: this.env.SMTP_HOST, port,
                secure: this.env.SMTP_SECURE ?? (port === '465' ? 'true' : 'false'),
                user: this.env.SMTP_USER, password: this.env.SMTP_PASSWORD, from: this.env.SMTP_FROM,
            });
            return parsed.success ? { provider, ...parsed.data } as const : null;
        }
        if (provider !== 'webhook' || !this.env.PASSWORD_RESET_MAIL_SECRET?.trim()) return null;
        try {
            const url = new URL(this.env.PASSWORD_RESET_MAIL_WEBHOOK ?? '');
            if (url.protocol !== 'https:' || url.username || url.password || url.search || url.hash) return null;
            return { provider, url, secret: this.env.PASSWORD_RESET_MAIL_SECRET } as const;
        } catch { return null; }
    }

    available(): boolean { return this.configuration() !== null; }

    async send(email: string, code: string): Promise<void> {
        const config = this.configuration();
        if (!config) throw new Error('Password reset mail is not configured');
        if (config.provider === 'webhook') {
            const response = await this.request(config.url, {
                method: 'POST', redirect: 'error', signal: AbortSignal.timeout(10000),
                headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${config.secret}` },
                body: JSON.stringify({ template: 'password-reset', to: email, code, expiresInMinutes: 15 }),
            });
            if (!response.ok) throw new Error('Password reset delivery failed');
            return;
        }
        const transport = this.transport({
            host: config.host, port: config.port, secure: config.secure === 'true',
            requireTLS: true, tls: { minVersion: 'TLSv1.2', rejectUnauthorized: true },
            // Without forceAuth, a relay that omits AUTH can accept the code anonymously.
            forceAuth: true, auth: { user: config.user, pass: config.password },
            connectionTimeout: 10000, greetingTimeout: 10000, socketTimeout: 10000,
            disableFileAccess: true, disableUrlAccess: true, logger: false, debug: false,
        });
        const result = await transport.sendMail({
            from: { name: 'Elyrii', address: config.from }, to: { address: email, name: '' },
            subject: 'Réinitialise ton mot de passe Elyrii',
            text: `Tu as demandé à réinitialiser ton mot de passe Elyrii.\n\nCopie ce code dans l’application :\n\n${code}\n\nCe code est valable 15 minutes et ne peut être utilisé qu’une seule fois.\nSi tu n’es pas à l’origine de cette demande, ignore cet email. Ton mot de passe reste inchangé.`,
        });
        if (!result.accepted.length || result.rejected.length) throw new Error('Password reset delivery rejected');
    }
}

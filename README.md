This is a [Next.js](https://nextjs.org) project bootstrapped with [`create-next-app`](https://nextjs.org/docs/app/api-reference/cli/create-next-app).

## Getting Started

First, run the development server:

```bash
npm run dev
# or
yarn dev
# or
pnpm dev
# or
bun dev
```

Open [http://localhost:3000](http://localhost:3000) with your browser to see the result.

You can start editing the page by modifying `app/page.tsx`. The page auto-updates as you edit the file.

This project uses [`next/font`](https://nextjs.org/docs/app/building-your-application/optimizing/fonts) to automatically optimize and load [Geist](https://vercel.com/font), a new font family for Vercel.

## Learn More

To learn more about Next.js, take a look at the following resources:

- [Next.js Documentation](https://nextjs.org/docs) - learn about Next.js features and API.
- [Learn Next.js](https://nextjs.org/learn) - an interactive Next.js tutorial.

You can check out [the Next.js GitHub repository](https://github.com/vercel/next.js) - your feedback and contributions are welcome!

## Deploy on Vercel

The easiest way to deploy your Next.js app is to use the [Vercel Platform](https://vercel.com/new?utm_medium=default-template&filter=next.js&utm_source=create-next-app&utm_campaign=create-next-app-readme) from the creators of Next.js.

Check out our [Next.js deployment documentation](https://nextjs.org/docs/app/building-your-application/deploying) for more details.

## Flutter site deployment (www.sio2renovations.com)

Pushing an article to `content/article/` runs `.github/workflows/sync-articles.yml`, which:

1. regenerates `articles_data.dart` and builds the Flutter web app (frontend `build.sh`);
2. commits the build to the frontend repo;
3. cache-busts `main.dart.js` (frontend `cache-bust.sh`) and uploads the bundle over SFTP
   with `scripts/deploy/deploy-site.sh`, then checks the live site serves the new build.

| Setting | Kind | Value |
| --- | --- | --- |
| `FTP_USER` | secret | SFTP login |
| `FTP_PASSWORD` | secret | SFTP password (never printed: read via `lftp --env-password`) |
| `FTP_DRY_RUN` | variable | `false` to deploy for real; **any other value or unset = dry run** |

Safety: no remote file is ever deleted, the server host key is pinned in
`scripts/deploy/ovh-known-hosts` (regenerate with `ssh-keyscan` if OVH rotates it),
and `index.html` is uploaded last. Manual fallback: frontend `sync-build-to-desktop.sh`
then FileZilla.

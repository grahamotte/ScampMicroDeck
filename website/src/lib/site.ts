import { repoUrl } from "./repo";

export type Link = { label: string; url: string };

export type Site = {
  title: string;
  description: string;
  themeColor: string;
  themeColorDark?: string | null;
  appLayout?: boolean | null;
  tagline?: string | null;
  image?: string | null;
  appStoreId?: string | null;
  footerNote?: string | null;
  headerLinks?: Link[] | null;
  footerLinks?: Link[] | null;
};

export const pageTitle = (site: Site, title?: string | null) => {
  if (title) return `${title} · ${site.title}`;
  const tagline = site.tagline ?? (site.appLayout ? site.description : null);
  return tagline ? `${site.title}: ${tagline}` : site.title;
};

export const themeColors = (site: Site): { color: string; media?: string }[] =>
  site.themeColorDark
    ? [
        { color: site.themeColor, media: "(prefers-color-scheme: light)" },
        { color: site.themeColorDark, media: "(prefers-color-scheme: dark)" },
      ]
    : [{ color: site.themeColor }];

export const headerLinks = (site: Site, githubRepo?: string | null): Link[] => {
  if (site.headerLinks) return site.headerLinks;
  const repo = repoUrl(githubRepo);
  return repo ? [{ label: "GitHub", url: repo }] : [];
};

export const footerLinks = (site: Site, githubRepo?: string | null): Link[] => {
  if (site.footerLinks) return site.footerLinks;
  const repo = repoUrl(githubRepo);
  const repoLinks = repo
    ? [
        { label: "Source", url: repo },
        { label: "Releases", url: `${repo}/releases` },
        { label: "Issues", url: `${repo}/issues` },
      ]
    : [];
  return [...repoLinks, { label: "Privacy", url: "/privacy" }];
};

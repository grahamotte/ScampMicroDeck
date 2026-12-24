export const pagePaths = (files: string[]) =>
  files
    .map((file) => file.replace(/^\.\//, "/").replace(/\.\w+$/, "").replace(/\/index$/, "/"))
    .filter((path) => path !== "/404" && !/\[|\/_/.test(path))
    .sort();

export const sitemap = (site: URL, paths: string[]) =>
  [
    '<?xml version="1.0" encoding="UTF-8"?>',
    '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">',
    ...paths.map((path) => `  <url><loc>${new URL(path, site)}</loc></url>`),
    "</urlset>",
    "",
  ].join("\n");

export const robots = (site: URL) => `User-agent: *\nAllow: /\n\nSitemap: ${new URL("/sitemap.xml", site)}\n`;

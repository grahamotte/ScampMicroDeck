import { pagePaths, robots, sitemap } from "../../src/lib/crawlers";
import { describe, expect, test } from "vitest";

const site = new URL("https://example.com");

describe("pagePaths", () => {
  test("turns page files into sorted paths", () => {
    expect(pagePaths(["./privacy.astro", "./index.astro", "./docs/index.md", "./docs/setup.md"])).toEqual([
      "/",
      "/docs/",
      "/docs/setup",
      "/privacy",
    ]);
  });

  test("leaves out the 404 page, dynamic routes, and private files", () => {
    expect(pagePaths(["./404.astro", "./posts/[slug].astro", "./_draft.astro", "./docs/_part.astro"])).toEqual([]);
  });
});

describe("sitemap", () => {
  test("lists each path at the site's domain", () => {
    expect(sitemap(site, ["/", "/privacy"])).toBe(`<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
  <url><loc>https://example.com/</loc></url>
  <url><loc>https://example.com/privacy</loc></url>
</urlset>
`);
  });
});

describe("robots", () => {
  test("allows everything and points at the sitemap", () => {
    expect(robots(site)).toBe("User-agent: *\nAllow: /\n\nSitemap: https://example.com/sitemap.xml\n");
  });
});

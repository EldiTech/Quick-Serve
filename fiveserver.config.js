// Five Server (the IDE's "Go Live", port 5500) config.
// Serve the website folder, not the whole project: the pages link to /styles.css,
// /manage and /signup, which only resolve when Products/ is the root.
// Five Server maps /manage -> manage.html and /signup -> signup.html by itself.
module.exports = {
  root: "Products",
};

module views

pub const index_html = $embed_file('assets/index.html').to_string()
pub const style_css = $embed_file('assets/style.css').to_string()
pub const app_js = $embed_file('assets/app.js').to_string()

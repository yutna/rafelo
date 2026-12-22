class PagesController
  def show
    render_page "home/index", props: {}
  end
end

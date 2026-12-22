class PagesController
  def show
    render_page("home/index", props: {})
    render_page "sales/orders/index", props: {}
    render inertia: "home/index", props: {}
  end
end
